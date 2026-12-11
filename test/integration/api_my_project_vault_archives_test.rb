require "test_helper"

# v2, « Télécharger en zip » sur une sélection d'un coffre « Docs & fichiers » et
# « Rangés à la main » :
#   POST  /api/v1/my/projects/:project_id/vaults/:id/archive   (VaultBulk#download)
#   PATCH /api/v1/vaults/:id/reorder                           (Vault.reorder_children!)
# Ce que ce banc gèle :
# - un lecteur est refusé (403 read_only_project) : la v1 lui cache la sélection (#1204)
#   et garde `vaults#download` par l'écriture ;
# - la sélection se relit depuis les enfants actifs du dossier : un élément d'un
#   autre projet ou d'un autre hub ne rejoint jamais l'archive ;
# - la demande est horodatée (l'écran dit « en préparation ») et l'archive d'avant part ;
# - ranger à la main : l'ordre est écrit pour qui écrit, un lecteur est refusé.
class ApiMyProjectVaultArchivesTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @auth = auth_for(@moi)
  end

  def auth_for(user, hub: @hub)
    token = ApiToken.create!(user: user, hub: hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def projet(nom, membres: [ @moi ], hub: @hub)
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: "invite_only")
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      coffre = p.install_tool!(kind: "vault", creator: @autre).root_recording
      [ p, coffre ]
    end
  end

  def document(projet, parent, titre)
    Current.set(user: @autre, hub: projet.hub) { Document.post!(parent, creator: @autre, title: titre, body: "<div>#{titre}</div>") }
  end

  def archive_path(p, dossier) = "/api/v1/my/projects/#{p.id}/vaults/#{dossier.id}/archive"
  def erreur = JSON.parse(response.body).dig("error", "code")

  test "une sélection part en archive : horodatée, ancienne archive purgée, seulement les éléments du dossier" do
    p, coffre = projet("Verger")
    a = document(p, coffre, "Plan")
    b = document(p, coffre, "Coupe")
    coffre.recordable.archive.attach(io: StringIO.new("vieux"), filename: "vieux.zip", content_type: "application/zip")

    assert_enqueued_with(job: VaultZipJob) do
      post archive_path(p, coffre), params: { ids: [ a.id, b.id ] }, headers: @auth, as: :json
    end
    assert_response :accepted
    corps = JSON.parse(response.body)
    assert_equal [ "download", 2, "preparing" ], [ corps["bulk_action"], corps["count"], corps.dig("archive", "state") ]
    assert coffre.recordable.reload.archive_preparing?
    job = enqueued_jobs.find { _1["job_class"] == "VaultZipJob" }
    assert_equal [ a.id, b.id ].sort, job["arguments"].first["only_ids"].sort
    assert_equal @moi.id, job["arguments"].first["user_id"]
  end

  test "un lecteur est refusé : rien n'est enfilé, l'archive attachée reste, la demande n'est pas horodatée" do
    p, coffre = projet("Lecture", membres: [])
    a = document(p, coffre, "Plan")
    coffre.recordable.archive.attach(io: StringIO.new("vieux"), filename: "vieux.zip", content_type: "application/zip")
    assert_no_enqueued_jobs(only: VaultZipJob) do
      post archive_path(p, coffre), params: { ids: [ a.id ] }, headers: @auth, as: :json
    end
    assert_response :forbidden
    assert_equal "read_only_project", erreur
    assert coffre.recordable.reload.archive.attached?
    assert_nil coffre.recordable.archive_requested_at
  end

  test "un élément d'un autre projet ou d'un autre hub ne rejoint pas l'archive" do
    p, coffre = projet("Verger")
    autre, coffre_autre = projet("Ailleurs")
    ailleurs = document(autre, coffre_autre, "Intrus")
    etranger, coffre_etranger = projet("Catalan", hub: hubs(:catalunya), membres: [])
    loin = document(etranger, coffre_etranger, "Loin")

    assert_no_enqueued_jobs(only: VaultZipJob) do
      post archive_path(p, coffre), params: { ids: [ ailleurs.id, loin.id ] }, headers: @auth, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "empty_selection", erreur
    assert_not coffre.recordable.reload.archive_preparing?

    # Un dossier d'un autre projet : introuvable.
    post archive_path(p, coffre_autre), params: { ids: [ ailleurs.id ] }, headers: @auth, as: :json
    assert_response :not_found
  end

  test "sans session ni jeton : 401" do
    p, coffre = projet("Verger")
    post archive_path(p, coffre), params: { ids: [ 1 ] }, as: :json
    assert_response :unauthorized
  end

  test "ranger à la main : l'ordre est écrit pour qui écrit" do
    p, coffre = projet("Verger")
    a = document(p, coffre, "A")
    b = document(p, coffre, "B")
    patch "/api/v1/vaults/#{coffre.id}/reorder", params: { ids: [ b.id, a.id ] }, headers: @auth, as: :json
    assert_response :no_content
    assert_equal [ 0, 1 ], [ b.reload.position, a.reload.position ]
  end

  test "ranger à la main : un lecteur est refusé et rien ne bouge" do
    p, coffre = projet("Lecture", membres: [])
    a = document(p, coffre, "A")
    b = document(p, coffre, "B")
    avant = [ a.position, b.position ]
    patch "/api/v1/vaults/#{coffre.id}/reorder", params: { ids: [ b.id, a.id ] }, headers: @auth, as: :json
    assert_response :forbidden
    assert_equal "read_only_project", erreur
    assert_equal avant, [ a.reload.position, b.reload.position ]
  end
end
