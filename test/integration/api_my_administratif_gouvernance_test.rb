require "test_helper"

# v2 : les Assemblées générales (`/api/v1/my/administration/assemblies`) et la
# Gouvernance (`…/gouvernance`, `…/gouvernance/ubo`) d'Administratif en React.
# Les registres légaux de l'ASBL gardent la sémantique de la v1 : un mandat
# terminé reste dans l'historique du conseil, une AG qui a approuvé des
# comptes ne se supprime pas, la confirmation UBO est datée.
class ApiMyAdministratifGouvernanceTest < ActionDispatch::IntegrationTest
  AG = "/api/v1/my/administration/assemblies".freeze
  GOUV = "/api/v1/my/administration/governance".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
  end

  def admin! = Membership.find_by!(user: @user, hub: @hub).update!(role: "admin")
  def membre! = Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")

  def televerse(name)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF-1.4 exemple"), filename: name, content_type: "application/pdf",
                                           metadata: { "api_upload" => { "user_id" => @user.id, "hub_id" => @hub.id } }).signed_id
  end

  test "sans le grant administratio : 403" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get AG
    assert_response :forbidden
    get GOUV
    assert_response :forbidden
  end

  test "les AG : la prochaine mise en avant, les autres de la plus récente à la plus ancienne, la barre vers la v2" do
    past = @hub.general_assemblies.create!(held_on: Date.current - 200, title: "AG ordinaire de printemps")
    former = @hub.general_assemblies.create!(held_on: Date.current - 400)
    following = @hub.general_assemblies.create!(held_on: Date.current + 12, notes: "Ordre du jour : comptes")
    distant = @hub.general_assemblies.create!(held_on: Date.current + 300)
    get AG
    assert_response :success
    body = response.parsed_body["administratif_assemblees"]
    assert_equal following.id, body.dig("prochaine", "id")
    assert_equal 12, body.dig("prochaine", "jours")
    ids = body["lignes"].map { _1["id"] }
    assert_equal [ distant.id, past.id, former.id ], ids & [ distant.id, past.id, former.id ]
    assert_not_includes ids, following.id
    assert_equal "AG ordinaire de printemps", body["lignes"].find { _1["id"] == past.id }["title"]
    entries = body.dig("barre", "groupes").flat_map { _1["entrees"] }
    assert_match %r{\A/app/administration/assemblies\?}, entries.find { _1["cle"] == "general_assemblies" }["url"]
    assert_match %r{\A/app/administration/governance\?}, entries.find { _1["cle"] == "governance" }["url"]
  end

  test "les AG : la structure choisie filtre la liste et la prochaine, une structure d'un autre hub ne filtre rien, l'état vide le dit" do
    get AG
    assert_equal true, response.parsed_body.dig("administratif_assemblees", "aucune")
    other = structures(:yggdrasil)
    at_us = @hub.general_assemblies.create!(held_on: Date.current - 30, title: "AG Semisto", structure: @structure)
    at_other = @hub.general_assemblies.create!(held_on: Date.current + 20, title: "AG Yggdrasil", structure: other)
    elsewhere = structures(:catalunya_default)
    other_hub = hubs(:catalunya).general_assemblies.create!(held_on: Date.current - 10, title: "AG d'un autre hub", structure: elsewhere)

    get AG
    body = response.parsed_body["administratif_assemblees"]
    assert_equal false, body["aucune"]
    assert_equal at_other.id, body.dig("prochaine", "id")
    assert_equal other.name, body.dig("prochaine", "structure", "nom"), "la structure de chaque AG est dite (le badge)"
    assert_includes body["lignes"].map { _1["id"] }, at_us.id
    assert_not_includes body["lignes"].map { _1["id"] }, other_hub.id

    get AG, params: { structure_id: other.id }
    body = response.parsed_body["administratif_assemblees"]
    assert_equal at_other.id, body.dig("prochaine", "id")
    assert_empty body["lignes"].map { _1["id"] } & [ at_us.id ]

    get AG, params: { structure_id: @structure.id }
    body = response.parsed_body["administratif_assemblees"]
    assert_nil body["prochaine"]
    assert_equal [ at_us.id ], body["lignes"].map { _1["id"] }

    get AG, params: { structure_id: elsewhere.id }
    assert_includes response.parsed_body.dig("administratif_assemblees", "lignes").map { _1["id"] }, at_us.id, "une structure d'ailleurs ne filtre rien"
  end

  test "les documents : ajoutés par signed_id à la création et à la modification, sans remplacer, retirés un par un" do
    post "/api/v1/administratio/general_assemblies", params: { held_on: "2027-03-20", title: "AG 2027", documents: [ televerse("convocation.pdf") ] },
                                                     as: :json, headers: MEME_ORIGINE
    assert_response :created
    ag = @hub.general_assemblies.find(response.parsed_body.dig("assembly", "id"))
    assert_equal [ "convocation.pdf" ], ag.documents.map { _1.filename.to_s }

    patch "/api/v1/administratio/general_assemblies/#{ag.id}", params: { notes: "Quorum atteint", documents: [ televerse("pv.pdf") ] },
                                                               as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal %w[convocation.pdf pv.pdf], ag.reload.documents.map { _1.filename.to_s }.sort

    get AG
    row = response.parsed_body.dig("administratif_assemblees", "prochaine")
    row = response.parsed_body.dig("administratif_assemblees", "lignes").find { _1["id"] == ag.id } if row&.dig("id") != ag.id
    assert_equal %w[convocation.pdf pv.pdf], row["documents"].map { _1["nom"] }.sort
    assert(row["documents"].all? { _1["url"].start_with?("/rails/active_storage/") })

    foreign = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "autre.pdf", content_type: "application/pdf").signed_id
    patch "/api/v1/administratio/general_assemblies/#{ag.id}", params: { documents: [ foreign ] }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal 2, ag.reload.documents.count, "un fichier qui n'a pas été envoyé par moi pour ce hub est refusé"
  end

  test "une AG qui a approuvé des comptes ne se supprime pas, et la liste le dit" do
    ag = @hub.general_assemblies.create!(held_on: Date.new(2026, 5, 20), structure: @structure)
    FiscalYear.ensure_for(@structure)
    year = @structure.fiscal_years.order(:starts_on).first
    year.update_columns(approved_by_assembly_id: ag.id)
    get AG
    row = response.parsed_body.dig("administratif_assemblees", "lignes").find { _1["id"] == ag.id }
    assert_match(/a approuvé les comptes/, row["suppression"])
    delete "/api/v1/administratio/general_assemblies/#{ag.id}", as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert GeneralAssembly.exists?(ag.id)
  end

  test "la gouvernance : conseil en fonction et terminé, alertes, UBO, registre ; listes du formulaire pour un admin" do
    admin!
    m = @hub.board_mandates.create!(structure: @structure, full_name: "Maëlle Exemple", role: "tresorier",
                                    starts_on: 2.months.ago.to_date, ends_on: 1.month.from_now.to_date)
    @hub.board_mandates.create!(structure: @structure, full_name: "Ancien Exemple", role: "president",
                                starts_on: 3.years.ago.to_date, ended_on: 1.year.ago.to_date)
    get GOUV
    assert_response :success
    g = response.parsed_body["administratif_gouvernance"]
    assert_equal @structure.id, g.dig("structure", "id")
    assert g["admin"]
    in_office = g.dig("conseil", "en_fonction").sole
    assert_equal m.id, in_office["id"]
    assert_equal %w[to_publish expiring], in_office["alertes"].map { _1["cle"] }
    assert_equal [ "Ancien Exemple" ], g.dig("conseil", "termines").map { _1["full_name"] }
    assert_equal "never", g.dig("ubo", "statut")
    assert_match %r{/administratio/governance/registry\?structure_id=#{@structure.id}}, g.dig("registre", "pdf")
    assert_includes g.dig("options", "roles").map { _1["cle"] }, "tresorier"

    # Un mandat clos garde sa trace : il passe dans l'historique.
    patch "/api/v1/administratio/mandates/#{m.id}", params: { ended_on: Date.current.iso8601 }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    get GOUV
    g = response.parsed_body["administratif_gouvernance"]
    assert_empty g.dig("conseil", "en_fonction")
    assert_includes g.dig("conseil", "termines").map { _1["full_name"] }, "Maëlle Exemple"
  end

  test "l'UBO : un admin inscrit la confirmation datée ; un membre lit sans pouvoir écrire" do
    admin!
    [ "pas une date", "3", "03/12/2026", (Date.current + 1).iso8601 ].each do |unreadable_or_future|
      post "#{GOUV}/ubo", params: { confirmed_on: unreadable_or_future }, as: :json, headers: MEME_ORIGINE
      assert_response :unprocessable_content
      assert_equal "ubo_bad_date", response.parsed_body.dig("error", "code"), unreadable_or_future
    end
    assert_nil @structure.reload.ubo_confirmed_on

    post "#{GOUV}/ubo", params: { confirmed_on: Date.current.iso8601, structure_id: @structure.id }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal Date.current, @structure.reload.ubo_confirmed_on
    assert_equal "ok", response.parsed_body.dig("administratif_gouvernance", "ubo", "statut")

    membre!
    get GOUV
    g = response.parsed_body["administratif_gouvernance"]
    assert_not g["admin"]
    assert_nil g["options"], "les listes du formulaire de mandat ne vont qu'aux admins"
    post "#{GOUV}/ubo", params: { confirmed_on: (Date.current + 1).iso8601 }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    assert_equal Date.current, @structure.reload.ubo_confirmed_on
    post "/api/v1/administratio/mandates", params: { structure_id: @structure.id, full_name: "X Exemple", role: "administrateur", starts_on: Date.current.iso8601 },
                                           as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
  end

  test "le registre des membres : les effectifs sans domicile, avec le lien vers leur registre" do
    e = MemberEnrollment.enroll!(hub: @hub, email: "zoe@exemple.org", name: "Zoé Exemple", membership_type: "effectif")
    e.update!(structure: @structure) if e.structure_id != @structure.id
    get GOUV
    register = response.parsed_body.dig("administratif_gouvernance", "registre")
    assert_operator register["effectifs"], :>=, 1
    missing = register["sans_domicile"].find { _1["id"] == e.id }
    assert_equal "Zoé Exemple", missing["nom"]
    assert_equal "/app/administration/members?record=#{e.id}&structure_id=#{e.structure_id}", missing["url"], "le domicile se corrige dans le tiroir du membre"
  end

  test "le membre lié et les notes d'un mandat ne vont qu'aux admins, ici comme à /administratio/mandates" do
    linked = MemberEnrollment.enroll!(hub: @hub, email: "zoe.mandat@exemple.org", name: "Zoé Exemple", membership_type: "effectif").member
    m = @hub.board_mandates.create!(structure: @structure, member: linked, full_name: "Zoé Exemple", role: "secretaire",
                                    starts_on: Date.current - 10, notes: "Note interne au conseil")
    membre!
    get GOUV
    seen = response.parsed_body.dig("administratif_gouvernance", "conseil", "en_fonction").find { _1["id"] == m.id }
    assert_nil seen["notes"]
    assert_nil seen["member_id"]
    get "/api/v1/administratio/mandates"
    seen = response.parsed_body["board_mandates"].find { _1["id"] == m.id }
    assert_nil seen["notes"]
    assert_nil seen["member_id"]

    admin!
    get GOUV
    seen = response.parsed_body.dig("administratif_gouvernance", "conseil", "en_fonction").find { _1["id"] == m.id }
    assert_equal "Note interne au conseil", seen["notes"]
    assert_equal linked.id, seen["member_id"]
    get "/api/v1/administratio/mandates"
    assert_equal "Note interne au conseil", response.parsed_body["board_mandates"].find { _1["id"] == m.id }["notes"]
  end

  test "l'UBO d'une structure inconnue ou d'un autre hub : 404, sans repli sur la structure par défaut" do
    admin!
    other = Structure.default_for(hubs(:catalunya))
    [ other.id, 0 ].each do |id|
      post "#{GOUV}/ubo", params: { structure_id: id, confirmed_on: Date.current.iso8601 }, as: :json, headers: MEME_ORIGINE
      assert_response :not_found
    end
    assert_nil @structure.reload.ubo_confirmed_on
    assert_nil other.reload.ubo_confirmed_on
  end

  # Un hub sans structure ne se crée pas par l'écran (l'adhésion en exige une) ;
  # on le simule en ôtant la structure par défaut que la gouvernance regarde.
  test "sans structure à regarder : un état vide, pas une erreur" do
    admin!
    stub_singleton(Structure, :default_for, ->(_hub) { nil }) do
      get GOUV
      assert_response :success
      g = response.parsed_body["administratif_gouvernance"]
      assert_nil g["structure"]
      assert_nil g["ubo"]
      assert_nil g["registre"]
      assert_empty g.dig("conseil", "en_fonction")
      post "#{GOUV}/ubo", params: { confirmed_on: Date.current.iso8601 }, as: :json, headers: MEME_ORIGINE
      assert_response :not_found
    end
  end

  test "isolation : une structure d'un autre hub ne sélectionne rien" do
    other = Structure.default_for(hubs(:catalunya))
    get GOUV, params: { structure_id: other.id }
    assert_equal @structure.id, response.parsed_body.dig("administratif_gouvernance", "structure", "id")
    ag = hubs(:catalunya).general_assemblies.create!(held_on: Date.current + 5)
    get AG
    body = response.parsed_body["administratif_assemblees"]
    assert_not_includes ([ body["prochaine"] ] + body["lignes"]).compact.map { _1["id"] }, ag.id
  end
end
