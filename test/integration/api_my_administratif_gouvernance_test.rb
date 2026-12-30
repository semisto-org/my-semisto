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

  def televerse(nom)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF-1.4 exemple"), filename: nom, content_type: "application/pdf",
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
    passee = @hub.general_assemblies.create!(held_on: Date.current - 200, title: "AG ordinaire de printemps")
    ancienne = @hub.general_assemblies.create!(held_on: Date.current - 400)
    prochaine = @hub.general_assemblies.create!(held_on: Date.current + 12, notes: "Ordre du jour : comptes")
    lointaine = @hub.general_assemblies.create!(held_on: Date.current + 300)
    get AG
    assert_response :success
    corps = response.parsed_body["administratif_assemblees"]
    assert_equal prochaine.id, corps.dig("prochaine", "id")
    assert_equal 12, corps.dig("prochaine", "jours")
    ids = corps["lignes"].map { _1["id"] }
    assert_equal [ lointaine.id, passee.id, ancienne.id ], ids & [ lointaine.id, passee.id, ancienne.id ]
    assert_not_includes ids, prochaine.id
    assert_equal "AG ordinaire de printemps", corps["lignes"].find { _1["id"] == passee.id }["title"]
    entrees = corps.dig("barre", "groupes").flat_map { _1["entrees"] }
    assert_match %r{\A/app/administration/assemblies\?}, entrees.find { _1["cle"] == "general_assemblies" }["url"]
    assert_match %r{\A/app/administration/governance\?}, entrees.find { _1["cle"] == "governance" }["url"]
  end

  test "les AG : la structure choisie filtre la liste et la prochaine, une structure d'un autre hub ne filtre rien, l'état vide le dit" do
    get AG
    assert_equal true, response.parsed_body.dig("administratif_assemblees", "aucune")
    autre = structures(:yggdrasil)
    chez_nous = @hub.general_assemblies.create!(held_on: Date.current - 30, title: "AG Semisto", structure: @structure)
    chez_autre = @hub.general_assemblies.create!(held_on: Date.current + 20, title: "AG Yggdrasil", structure: autre)
    ailleurs = structures(:catalunya_default)
    autre_hub = hubs(:catalunya).general_assemblies.create!(held_on: Date.current - 10, title: "AG d'un autre hub", structure: ailleurs)

    get AG
    corps = response.parsed_body["administratif_assemblees"]
    assert_equal false, corps["aucune"]
    assert_equal chez_autre.id, corps.dig("prochaine", "id")
    assert_equal autre.name, corps.dig("prochaine", "structure", "nom"), "la structure de chaque AG est dite (le badge)"
    assert_includes corps["lignes"].map { _1["id"] }, chez_nous.id
    assert_not_includes corps["lignes"].map { _1["id"] }, autre_hub.id

    get AG, params: { structure_id: autre.id }
    corps = response.parsed_body["administratif_assemblees"]
    assert_equal chez_autre.id, corps.dig("prochaine", "id")
    assert_empty corps["lignes"].map { _1["id"] } & [ chez_nous.id ]

    get AG, params: { structure_id: @structure.id }
    corps = response.parsed_body["administratif_assemblees"]
    assert_nil corps["prochaine"]
    assert_equal [ chez_nous.id ], corps["lignes"].map { _1["id"] }

    get AG, params: { structure_id: ailleurs.id }
    assert_includes response.parsed_body.dig("administratif_assemblees", "lignes").map { _1["id"] }, chez_nous.id, "une structure d'ailleurs ne filtre rien"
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
    ligne = response.parsed_body.dig("administratif_assemblees", "prochaine")
    ligne = response.parsed_body.dig("administratif_assemblees", "lignes").find { _1["id"] == ag.id } if ligne&.dig("id") != ag.id
    assert_equal %w[convocation.pdf pv.pdf], ligne["documents"].map { _1["nom"] }.sort
    assert(ligne["documents"].all? { _1["url"].start_with?("/rails/active_storage/") })

    etranger = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "autre.pdf", content_type: "application/pdf").signed_id
    patch "/api/v1/administratio/general_assemblies/#{ag.id}", params: { documents: [ etranger ] }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal 2, ag.reload.documents.count, "un fichier qui n'a pas été envoyé par moi pour ce hub est refusé"
  end

  test "une AG qui a approuvé des comptes ne se supprime pas, et la liste le dit" do
    ag = @hub.general_assemblies.create!(held_on: Date.new(2026, 5, 20), structure: @structure)
    FiscalYear.ensure_for(@structure)
    annee = @structure.fiscal_years.order(:starts_on).first
    annee.update_columns(approved_by_assembly_id: ag.id)
    get AG
    ligne = response.parsed_body.dig("administratif_assemblees", "lignes").find { _1["id"] == ag.id }
    assert_match(/a approuvé les comptes/, ligne["suppression"])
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
    en_fonction = g.dig("conseil", "en_fonction").sole
    assert_equal m.id, en_fonction["id"]
    assert_equal %w[to_publish expiring], en_fonction["alertes"].map { _1["cle"] }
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
    [ "pas une date", "3", "03/12/2026", (Date.current + 1).iso8601 ].each do |illisible_ou_future|
      post "#{GOUV}/ubo", params: { confirmed_on: illisible_ou_future }, as: :json, headers: MEME_ORIGINE
      assert_response :unprocessable_content
      assert_equal "ubo_bad_date", response.parsed_body.dig("error", "code"), illisible_ou_future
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
    registre = response.parsed_body.dig("administratif_gouvernance", "registre")
    assert_operator registre["effectifs"], :>=, 1
    manque = registre["sans_domicile"].find { _1["id"] == e.id }
    assert_equal "Zoé Exemple", manque["nom"]
    assert_equal "/app/administration/members?record=#{e.id}&structure_id=#{e.structure_id}", manque["url"], "le domicile se corrige dans le tiroir du membre"
  end

  test "le membre lié et les notes d'un mandat ne vont qu'aux admins, ici comme à /administratio/mandates" do
    lie = MemberEnrollment.enroll!(hub: @hub, email: "zoe.mandat@exemple.org", name: "Zoé Exemple", membership_type: "effectif").member
    m = @hub.board_mandates.create!(structure: @structure, member: lie, full_name: "Zoé Exemple", role: "secretaire",
                                    starts_on: Date.current - 10, notes: "Note interne au conseil")
    membre!
    get GOUV
    vu = response.parsed_body.dig("administratif_gouvernance", "conseil", "en_fonction").find { _1["id"] == m.id }
    assert_nil vu["notes"]
    assert_nil vu["member_id"]
    get "/api/v1/administratio/mandates"
    vu = response.parsed_body["board_mandates"].find { _1["id"] == m.id }
    assert_nil vu["notes"]
    assert_nil vu["member_id"]

    admin!
    get GOUV
    vu = response.parsed_body.dig("administratif_gouvernance", "conseil", "en_fonction").find { _1["id"] == m.id }
    assert_equal "Note interne au conseil", vu["notes"]
    assert_equal lie.id, vu["member_id"]
    get "/api/v1/administratio/mandates"
    assert_equal "Note interne au conseil", response.parsed_body["board_mandates"].find { _1["id"] == m.id }["notes"]
  end

  test "l'UBO d'une structure inconnue ou d'un autre hub : 404, sans repli sur la structure par défaut" do
    admin!
    autre = Structure.default_for(hubs(:catalunya))
    [ autre.id, 0 ].each do |id|
      post "#{GOUV}/ubo", params: { structure_id: id, confirmed_on: Date.current.iso8601 }, as: :json, headers: MEME_ORIGINE
      assert_response :not_found
    end
    assert_nil @structure.reload.ubo_confirmed_on
    assert_nil autre.reload.ubo_confirmed_on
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
    autre = Structure.default_for(hubs(:catalunya))
    get GOUV, params: { structure_id: autre.id }
    assert_equal @structure.id, response.parsed_body.dig("administratif_gouvernance", "structure", "id")
    ag = hubs(:catalunya).general_assemblies.create!(held_on: Date.current + 5)
    get AG
    corps = response.parsed_body["administratif_assemblees"]
    assert_not_includes ([ corps["prochaine"] ] + corps["lignes"]).compact.map { _1["id"] }, ag.id
  end
end
