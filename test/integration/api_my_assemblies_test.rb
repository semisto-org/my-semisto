require "test_helper"

# v2, la fiche d'une AG de l'espace membre (GET /api/v1/my/assemblies/:id),
# jumelle de `MySemisto::AssembliesController#show`. Ce que ce banc gèle :
# - un effectif lit date, titre, ordre du jour et documents de l'AG de ses périodes ;
# - un adhérent, une AG hors de ses périodes ou d'un autre hub : 404 opaque ;
# - hors association : 403 not_a_member ; sans fiche : 404 no_member ;
# - lecture seule : la prise d'identité lit, un jeton projecto lit, aucun geste n'existe.
# Personnes fictives.
class ApiMyAssembliesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    @member.member_enrollments.destroy_all
    @enrollment = MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active",
                                           membership_type: "adherent", joined_on: Date.new(2026, 1, 10))
    @ag = @hub.general_assemblies.create!(held_on: Date.new(2026, 9, 12), title: "AG 2026", notes: "Ordre du jour\nComptes 2025")
    @ag.documents.attach(io: StringIO.new("PV"), filename: "pv-2026.txt", content_type: "text/plain")
    sign_in_as @user
  end

  def body = JSON.parse(response.body)
  def lire(id = @ag.id, headers = {}) = get("/api/v1/my/assemblies/#{id}", headers: headers)

  test "un effectif lit la fiche : date, titre, ordre du jour, documents téléchargeables" do
    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 8, 1))
    lire
    assert_response :success
    a = body["member_assembly"]
    assert_equal @ag.id, a["id"]
    assert_equal "12 septembre 2026", a["date"]
    assert_equal "2026-09-12", a["held_on"]
    assert_equal "AG 2026", a["title"]
    assert_equal "Ordre du jour\nComptes 2025", a["notes"]
    doc = a["documents"].sole
    assert_equal "pv-2026.txt", doc["filename"]
    assert_match %r{\A/rails/active_storage/blobs/}, doc["download_url"]
    get doc["download_url"]
    assert_response :redirect
  end

  test "sans titre ni notes ni documents : null et liste vide" do
    bare = @hub.general_assemblies.create!(held_on: Date.new(2026, 10, 3))
    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 8, 1))
    lire(bare.id)
    a = body["member_assembly"]
    assert_nil a["title"]
    assert_nil a["notes"]
    assert_empty a["documents"]
  end

  test "un adhérent ne voit aucune AG (404 opaque)" do
    lire
    assert_response :not_found
    assert_equal "not_found", body.dig("error", "code")
  end

  test "une AG hors de ses périodes d'effectif, inexistante ou d'un autre hub : 404" do
    former = @hub.general_assemblies.create!(held_on: Date.new(2025, 6, 14), title: "AG passée")
    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 8, 1))
    lire(former.id)
    assert_response :not_found
    lire(0)
    assert_response :not_found

    other = hubs(:catalunya).general_assemblies.create!(held_on: Date.new(2026, 9, 12), title: "AG d'ailleurs")
    lire(other.id)
    assert_response :not_found
  end

  test "hors association 403 not_a_member ; sans fiche 404 no_member" do
    MemberEnrollment.where(member: @member).destroy_all
    lire
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    reset!
    without = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: without, role: "member")
    without.update_columns(member_id: nil)
    sign_in_as without
    lire
    assert_response :not_found
    assert_equal "no_member", body.dig("error", "code")
  end

  test "un jeton projecto lit la fiche ; sans le scope, refus" do
    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 8, 1))
    ok = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    reset!
    lire(@ag.id, { "Authorization" => "Bearer #{ok.raw_token}", "X-Hub-Id" => @hub.id.to_s })
    assert_response :success
    assert_equal "AG 2026", body.dig("member_assembly", "title")

    other = ApiToken.create!(user: @user, name: "autre-#{SecureRandom.hex(3)}", scopes: %w[academio])
    lire(@ag.id, { "Authorization" => "Bearer #{other.raw_token}", "X-Hub-Id" => @hub.id.to_s })
    assert_response :forbidden
  end

  test "la prise d'identité lit la fiche de la personne, sans geste" do
    target = users(:two)
    MemberEnrollment.where(member: target.member).destroy_all
    enr = MemberEnrollment.create!(member: target.member, hub: @hub, structure: structures(:semisto_asbl), status: "active",
                                   membership_type: "adherent", joined_on: Date.new(2026, 1, 10))
    enr.change_type!("effectif", effective_on: Date.new(2026, 8, 1))
    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    lire
    assert_response :success
    assert_equal "AG 2026", body.dig("member_assembly", "title")
  end
end
