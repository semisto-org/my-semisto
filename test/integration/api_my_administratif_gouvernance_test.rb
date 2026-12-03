require "test_helper"

# v2 : les Assemblées générales (`/api/v1/my/administratif/assemblees`) et la
# Gouvernance (`…/gouvernance`, `…/gouvernance/ubo`) d'Administratif en React.
# Les registres légaux de l'ASBL gardent la sémantique de la v1 : un mandat
# terminé reste dans l'historique du conseil, une AG qui a approuvé des
# comptes ne se supprime pas, la confirmation UBO est datée.
class ApiMyAdministratifGouvernanceTest < ActionDispatch::IntegrationTest
  AG = "/api/v1/my/administratif/assemblees".freeze
  GOUV = "/api/v1/my/administratif/gouvernance".freeze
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
  def membre! = Membership.find_by!(user: @user, hub: @hub).update!(role: "member")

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
    assert_match %r{\A/app/administratif/assemblees\?}, entrees.find { _1["cle"] == "general_assemblies" }["url"]
    assert_match %r{\A/app/administratif/gouvernance\?}, entrees.find { _1["cle"] == "governance" }["url"]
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
    post "#{GOUV}/ubo", params: { confirmed_on: "pas une date" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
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
    assert_match %r{/administratio/members/#{e.id}/edit_registry}, manque["url"]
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
