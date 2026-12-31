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
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @auth = auth_for(@me)
  end

  def auth_for(user, hub: @hub)
    token = ApiToken.create!(user: user, hub: hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def project(name, members: [ @me ], hub: @hub)
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: "invite_only")
      ([ @other_one ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      vault = p.install_tool!(kind: "vault", creator: @other_one).root_recording
      [ p, vault ]
    end
  end

  def document(project, parent, title)
    Current.set(user: @other_one, hub: project.hub) { Document.post!(parent, creator: @other_one, title: title, body: "<div>#{title}</div>") }
  end

  def archive_path(p, folder) = "/api/v1/my/projects/#{p.id}/vaults/#{folder.id}/archive"
  def error = JSON.parse(response.body).dig("error", "code")

  test "une sélection part en archive : horodatée, ancienne archive purgée, seulement les éléments du dossier" do
    p, vault = project("Verger")
    a = document(p, vault, "Plan")
    b = document(p, vault, "Coupe")
    vault.recordable.archive.attach(io: StringIO.new("vieux"), filename: "vieux.zip", content_type: "application/zip")

    assert_enqueued_with(job: VaultZipJob) do
      post archive_path(p, vault), params: { ids: [ a.id, b.id ] }, headers: @auth, as: :json
    end
    assert_response :accepted
    body = JSON.parse(response.body)
    assert_equal [ "download", 2, "preparing" ], [ body["bulk_action"], body["count"], body.dig("archive", "state") ]
    assert vault.recordable.reload.archive_preparing?
    job = enqueued_jobs.find { _1["job_class"] == "VaultZipJob" }
    assert_equal [ a.id, b.id ].sort, job["arguments"].first["only_ids"].sort
    assert_equal @me.id, job["arguments"].first["user_id"]
  end

  test "un lecteur est refusé : rien n'est enfilé, l'archive attachée reste, la demande n'est pas horodatée" do
    p, vault = project("Lecture", members: [])
    a = document(p, vault, "Plan")
    vault.recordable.archive.attach(io: StringIO.new("vieux"), filename: "vieux.zip", content_type: "application/zip")
    assert_no_enqueued_jobs(only: VaultZipJob) do
      post archive_path(p, vault), params: { ids: [ a.id ] }, headers: @auth, as: :json
    end
    assert_response :forbidden
    assert_equal "read_only_project", error
    assert vault.recordable.reload.archive.attached?
    assert_nil vault.recordable.archive_requested_at
  end

  test "un élément d'un autre projet ou d'un autre hub ne rejoint pas l'archive" do
    p, vault = project("Verger")
    other, other_vault = project("Ailleurs")
    elsewhere = document(other, other_vault, "Intrus")
    foreign, foreign_vault = project("Catalan", hub: hubs(:catalunya), members: [])
    far = document(foreign, foreign_vault, "Loin")

    assert_no_enqueued_jobs(only: VaultZipJob) do
      post archive_path(p, vault), params: { ids: [ elsewhere.id, far.id ] }, headers: @auth, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "empty_selection", error
    assert_not vault.recordable.reload.archive_preparing?

    # Un dossier d'un autre projet : introuvable.
    post archive_path(p, other_vault), params: { ids: [ elsewhere.id ] }, headers: @auth, as: :json
    assert_response :not_found
  end

  test "sans session ni jeton : 401" do
    p, vault = project("Verger")
    post archive_path(p, vault), params: { ids: [ 1 ] }, as: :json
    assert_response :unauthorized
  end

  test "ranger à la main : l'ordre est écrit pour qui écrit" do
    p, vault = project("Verger")
    a = document(p, vault, "A")
    b = document(p, vault, "B")
    patch "/api/v1/vaults/#{vault.id}/reorder", params: { ids: [ b.id, a.id ] }, headers: @auth, as: :json
    assert_response :no_content
    assert_equal [ 0, 1 ], [ b.reload.position, a.reload.position ]
  end

  test "ranger à la main : un lecteur est refusé et rien ne bouge" do
    p, vault = project("Lecture", members: [])
    a = document(p, vault, "A")
    b = document(p, vault, "B")
    before = [ a.position, b.position ]
    patch "/api/v1/vaults/#{vault.id}/reorder", params: { ids: [ b.id, a.id ] }, headers: @auth, as: :json
    assert_response :forbidden
    assert_equal "read_only_project", error
    assert_equal before, [ a.reload.position, b.reload.position ]
  end
end
