require "test_helper"
require_relative "../test_helpers/coda_test_helper"

# v2 (A24) : les Réglages d'Administratif (`/api/v1/my/administratif/…`), pour
# les écrans React structures, catégories, import CODA et journal des pièces.
# Les gestes sont ceux de la v1 et passent par les mêmes modèles ; la garde
# aussi (lentille administratio, rien hors du hub).
class ApiMyAdministratifReglagesTest < ActionDispatch::IntegrationTest
  include CodaTestHelper

  URL = "/api/v1/my/administratif".freeze
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    sign_in_as @user
    post switch_hub_path(@hub)
    @structure = Structure.default_for(@hub)
  end

  def ecrire(methode, chemin, params = {})
    public_send(methode, "#{URL}#{chemin}", params: params, as: :json, headers: ORIGINE)
    response.parsed_body
  end

  def bearer(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "reglages-#{SecureRandom.hex(3)}", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "sans la lentille administratio : 403 partout, rien d'écrit" do
    InterfaceGrant.where(user: @user).destroy_all
    %w[/structures /categories /coda /journal].each do |chemin|
      get "#{URL}#{chemin}"
      assert_response :forbidden, chemin
    end
    ecrire(:post, "/structures", name: "Asso Exemple")
    assert_response :forbidden
    ecrire(:post, "/categories", label: "Graines")
    assert_response :forbidden
    assert_not @hub.structures.exists?(name: "Asso Exemple")
    assert_not @hub.finance_categories.exists?(label: "Graines")
  end

  test "structures : la liste, ajouter, modifier, les refus par champ, supprimer une structure vide" do
    @hub.expenses.create!(name: "Plants", amount_excl_vat_cents: 100_00, vat_rate: "6", status: "paid",
                          invoice_date: Date.current, structure: @structure)
    get "#{URL}/structures"
    assert_response :success
    v = response.parsed_body["administratif_structures"]
    s = v["structures"].find { |x| x["id"] == @structure.id }
    assert_equal [ 1, false ], s.values_at("depenses", "supprimable")
    assert_includes s["manquant"], "l'IBAN"
    assert_equal %w[normal franchise], v["regimes"].map { |r| r["cle"] }
    assert v.dig("barre", "reglages").any? { |e| e["cle"] == "journal" && e["url"].start_with?("/app/administration/journal?") }

    r = ecrire(:post, "/structures", name: " Asso Exemple ", enterprise_number: "0123.456.789", vat_regime: "franchise")
    assert_response :created
    neuve = @hub.structures.find(r["structure_id"])
    assert_equal [ "Asso Exemple", "franchise" ], [ neuve.name, neuve.vat_regime ]
    assert_equal "Structure créée.", r["message"]

    r = ecrire(:patch, "/structures/#{neuve.id}", name: "", terms_url: "javascript:alert(1)", next_invoice_number: 0)
    assert_response :unprocessable_content
    assert_equal [ "Le nom doit être rempli(e)" ], r.dig("error", "champs", "name")
    assert r.dig("error", "champs", "terms_url").present?
    assert r.dig("error", "champs", "next_invoice_number").present?

    r = ecrire(:patch, "/structures/#{neuve.id}", iban: "BE00 0000 0000 0000", default: true, website: "https://exemple.org")
    assert_response :success
    assert neuve.reload.default?
    assert_not @structure.reload.default?, "une seule structure par défaut"

    ecrire(:delete, "/structures/#{@structure.id}")
    assert_response :unprocessable_content
    assert Structure.exists?(@structure.id), "une structure qui porte des pièces reste"
    ecrire(:delete, "/structures/#{neuve.id}")
    assert_response :success
    assert_not Structure.exists?(neuve.id)
  end

  # Les registres légaux d'une structure ne s'effacent pas avec elle : un
  # exercice clôturé, un mandat au CA (ils partaient en `dependent: :destroy`),
  # une assemblée ou une adhésion (ils levaient une clé étrangère, 500).
  test "structures : un registre légal empêche la suppression, l'écran ne l'offre pas" do
    supprimable = ->(s) { get "#{URL}/structures"; response.parsed_body.dig("administratif_structures", "structures").find { |x| x["id"] == s.id }["supprimable"] }

    gouvernee = @hub.structures.create!(name: "Asso Gouvernée", vat_regime: "franchise")
    exercice = @hub.fiscal_years.create!(structure: gouvernee, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    assert supprimable.(gouvernee), "un exercice ouvert part avec la structure"
    exercice.update_column(:status, "closed")
    mandat = @hub.board_mandates.create!(structure: gouvernee, full_name: "Ada Exemple", role: "administrateur", starts_on: Date.new(2025, 3, 1))
    assert_not supprimable.(gouvernee)
    r = ecrire(:delete, "/structures/#{gouvernee.id}")
    assert_response :unprocessable_content
    assert_equal "undeletable", r.dig("error", "code")
    assert_equal [ "Cette structure porte des mandats au conseil d'administration et des exercices clôturés : elle ne se supprime pas." ], r.dig("error", "messages")
    assert Structure.exists?(gouvernee.id)
    assert FiscalYear.exists?(exercice.id) && BoardMandate.exists?(mandat.id), "rien n'est effacé"

    reunie = @hub.structures.create!(name: "Asso Réunie", vat_regime: "franchise")
    @hub.general_assemblies.create!(held_on: Date.current + 10.days, title: "AG Exemple", structure: reunie)
    assert_not supprimable.(reunie)
    r = ecrire(:delete, "/structures/#{reunie.id}")
    assert_response :unprocessable_content
    assert_match "assemblées générales", r.dig("error", "messages").first
    assert Structure.exists?(reunie.id)

    adherente = @hub.structures.create!(name: "Asso Adhérente", vat_regime: "franchise")
    membre = Member.for_email!("jeanne.adherente@exemple.org", name: "Jeanne Exemple")
    @hub.member_enrollments.create!(member: membre, membership_type: "adherent", joined_on: Date.current, structure: adherente)
    assert_not supprimable.(adherente)
    ecrire(:delete, "/structures/#{adherente.id}")
    assert_response :unprocessable_content
    assert Structure.exists?(adherente.id)
  end

  test "structures : rien d'un autre hub" do
    ailleurs = structures(:catalunya_default)
    ecrire(:patch, "/structures/#{ailleurs.id}", name: "Prise")
    assert_response :not_found
    ecrire(:delete, "/structures/#{ailleurs.id}")
    assert_response :not_found
    assert_not_equal "Prise", ailleurs.reload.name
  end

  test "catégories : ajouter, renommer (les pièces suivent), ordonner, archiver, hors liste, supprimer en déplaçant" do
    a = @hub.add_finance_category!(label: "Plants", kind: "expense")
    b = @hub.add_finance_category!(label: "Outils", kind: "expense")
    depense = @hub.expenses.create!(name: "Pommiers", amount_excl_vat_cents: 80_00, vat_rate: "6", status: "paid",
                                    invoice_date: Date.current, structure: @structure, category: "Plants")
    @hub.expenses.create!(name: "Seaux", amount_excl_vat_cents: 20_00, vat_rate: "21", status: "paid",
                          invoice_date: Date.current, structure: @structure, category: "Divers atelier")

    get "#{URL}/categories"
    v = response.parsed_body["administratif_categories"]
    plants = v["actives"].find { |c| c["id"] == a.id }
    assert_equal [ 1, true ], plants.values_at("depenses", "premier")
    assert_equal [ "Divers atelier" ], v["hors_liste"].map { |h| h["libelle"] }
    assert_equal "expense", v["hors_liste"].first["cote"]

    r = ecrire(:post, "/categories", label: "Graines", kind: "both")
    assert_response :created
    assert_equal "Catégorie ajoutée.", r["message"]
    ecrire(:post, "/categories", label: "graines")
    assert_response :unprocessable_content
    assert response.parsed_body.dig("error", "champs", "label").present?

    r = ecrire(:patch, "/categories/#{a.id}", label: "Plants fruitiers")
    assert_response :success
    assert_equal "Catégorie mise à jour. 1 pièce a suivi.", r["message"]
    assert_equal "Plants fruitiers", depense.reload.category

    r = ecrire(:patch, "/categories/#{b.id}/deplacer", direction: "up")
    assert r["deplace"]
    assert_equal [ b.id, a.id ], @hub.finance_categories.ordered.limit(2).ids
    ecrire(:patch, "/categories/#{b.id}/deplacer", direction: "sideways")
    assert_response :unprocessable_content

    r = ecrire(:patch, "/categories/#{b.id}", enabled: false)
    assert_match(/archivée/, r["message"])
    assert_not b.reload.enabled?
    get "#{URL}/categories"
    assert_equal [ "Outils" ], response.parsed_body.dig("administratif_categories", "archivees").map { |c| c["label"] }

    r = ecrire(:post, "/categories/rattacher", from: "Divers atelier", into: a.id)
    assert_equal "Libellé rattaché à « Plants fruitiers ». 1 pièce a suivi.", r["message"]
    get "#{URL}/categories"
    assert_empty response.parsed_body.dig("administratif_categories", "hors_liste"), "le libellé rattaché sort de la liste « hors liste »"

    ecrire(:delete, "/categories/#{a.id}")
    assert_response :unprocessable_content, "des pièces la portent : il faut une catégorie qui les reçoit"
    r = ecrire(:delete, "/categories/#{a.id}", replace_with: b.id)
    assert_response :success
    assert_equal "deleted", r["resultat"]
    assert_equal "Outils", depense.reload.category
  end

  test "catégories : un libellé automatique ne se renomme pas ; rien d'un autre hub" do
    km = @hub.add_finance_category!(label: MileageClaim::EXPENSE_CATEGORY, kind: "expense")
    r = ecrire(:patch, "/categories/#{km.id}", label: "Autre chose")
    assert_response :unprocessable_content
    assert r.dig("error", "messages").first.present?
    ailleurs = hubs(:catalunya).add_finance_category!(label: "Ailleurs", kind: "both")
    ecrire(:patch, "/categories/#{ailleurs.id}", label: "Prise")
    assert_response :not_found
    ecrire(:post, "/categories/rattacher", from: "x", into: ailleurs.id)
    assert_response :not_found

    # Seul un libellé hors liste se rattache : ni un libellé automatique, ni une catégorie de la liste.
    plants = @hub.add_finance_category!(label: "Plants", kind: "expense")
    outils = @hub.add_finance_category!(label: "Outils", kind: "expense")
    [ VolunteerAllowance::EXPENSE_CATEGORY, " outils " ].each do |source|
      r = ecrire(:post, "/categories/rattacher", from: source, into: plants.id)
      assert_response :unprocessable_content, source
      assert_match "n'est pas un libellé hors liste", r.dig("error", "messages").first
    end
    assert outils.reload.persisted?
  end

  test "CODA : aperçu sans rien écrire, import, fiche et contrôle, défaire ; refus lisibles" do
    banque = @hub.cash_accounts.create!(name: "Banque Exemple", kind: "bank")
    texte = coda_text([
      { date: Date.new(2026, 10, 2), amount_cents: 150_00, name: "JEANNE EXEMPLE", account: "BE68539007547034", communication: "123456789012", structured: true },
      { date: Date.new(2026, 10, 6), amount_cents: -42_50, name: "PEPINIERE EXEMPLE", account: "BE71096123456769", communication: "Facture F-118" }
    ])
    get "#{URL}/coda"
    v = response.parsed_body["administratif_coda"]
    assert_equal [ banque.id ], v["comptes"].map { |c| c["id"] }
    assert_empty v["imports"]

    r = ecrire(:post, "/coda/apercu", cash_account_id: banque.id, content: texte, filename: "extrait.cod")
    assert_response :success
    a = r["apercu"]
    assert_equal({ "create" => 2, "adopt" => 0, "skip" => 0, "ignored" => 0 }, a["comptes"])
    assert a["iban_pose"]
    assert_equal [ "create", "Créé" ], a.dig("mouvements", 0).values_at("action", "libelle")
    assert_equal 0, banque.transactions.count, "l'aperçu n'écrit rien"

    r = ecrire(:post, "/coda", cash_account_id: banque.id, content: texte, filename: "extrait.cod")
    assert_response :created
    assert_equal "Extrait importé : 2 mouvements créés.", r["message"]
    get "#{URL}/coda"
    liste = response.parsed_body.dig("administratif_coda", "imports")
    assert_equal [ [ r["import_id"], "ok", false ] ], liste.map { |i| [ i["id"], i.dig("controle", "etat"), i["defait"] ] }, "l'historique montre l'import et son contrôle de solde"
    get "#{URL}/coda/#{r["import_id"]}"
    f = response.parsed_body["import"]
    assert_equal [ "ok", 2, 0 ], [ f.dig("controle", "etat"), f["mouvements"].size, f["bloquants"] ]
    assert f["fichier_url"].present?

    r = ecrire(:post, "/coda/apercu", cash_account_id: banque.id, content: texte)
    assert_equal 2, r.dig("apercu", "comptes", "skip"), "un extrait déjà importé ne crée aucun doublon"

    r = ecrire(:delete, "/coda/#{f["id"]}")
    assert_response :success
    assert_equal 0, banque.transactions.count
    ecrire(:delete, "/coda/#{f["id"]}")
    assert_response :unprocessable_content
    assert_equal "coda_refused", response.parsed_body.dig("error", "code")

    r = ecrire(:post, "/coda/apercu", cash_account_id: banque.id, content: "bonjour")
    assert_response :unprocessable_content
    assert_match "CODA", r.dig("error", "messages").first
    ecrire(:post, "/coda/apercu", cash_account_id: banque.id, content: "")
    assert_equal "no_file", response.parsed_body.dig("error", "code")
    ecrire(:post, "/coda/apercu", cash_account_id: banque.id, content: "0" * (2.megabytes + 1))
    assert_equal "too_large", response.parsed_body.dig("error", "code")
  end

  test "CODA : ni caisse ni compte d'un autre hub" do
    caisse = @hub.cash_accounts.create!(name: "Caisse", kind: "cash")
    ecrire(:post, "/coda/apercu", cash_account_id: caisse.id, content: "x")
    assert_response :not_found
    ailleurs = hubs(:catalunya).cash_accounts.create!(name: "Banque ailleurs", kind: "bank", structure: structures(:catalunya_default))
    ecrire(:post, "/coda", cash_account_id: ailleurs.id, content: "x")
    assert_response :not_found
  end

  test "journal : les gestes du hub, filtrés, avec la pièce, la chaîne intacte" do
    depense = @hub.expenses.create!(name: "Plants", amount_excl_vat_cents: 100_00, vat_rate: "6", status: "paid",
                                    invoice_date: Date.current, structure: @structure)
    depense.update!(amount_excl_vat_cents: 120_00)
    get "#{URL}/journal"
    assert_response :success
    v = response.parsed_body["administratif_journal"]
    assert v.dig("chaine", "intacte")
    ev = v["evenements"].find { |e| e.dig("piece", "id") == depense.id && e["action"] == "updated" }
    assert_equal [ "Dépense", "/app/administration/expenses?piece=#{depense.id}" ], ev["piece"].values_at("type_libelle", "url")
    assert ev["changements"].any?
    assert_not v.to_json.include?("—"), "pas de tiret cadratin à l'écran"

    get "#{URL}/journal", params: { type: "Revenue" }
    assert_empty response.parsed_body.dig("administratif_journal", "evenements")
    get "#{URL}/journal", params: { geste: "created", du: Date.current.iso8601, au: "pas une date" }
    v = response.parsed_body["administratif_journal"]
    assert v["evenements"].all? { |e| e["action"] == "created" }
    assert_nil v.dig("filtres", "au")

    depense.deletion_reason = "Doublon"
    depense.destroy!
    get "#{URL}/journal"
    supprime = response.parsed_body.dig("administratif_journal", "evenements").find { |e| e["action"] == "deleted" }
    assert_nil supprime.dig("piece", "url"), "une pièce supprimée n'a plus de lien"
    assert_equal "Doublon", supprime["motif"]
  end

  # Le journal ne montre jamais plus que l'écran : une note de kilométrage n'est
  # lue que par son auteur et les admins du hub, ses lignes de même, y compris
  # après sa suppression (l'auteur de l'instantané décide). v2 et v1.
  test "journal : un membre ne lit que ses notes de kilométrage, l'admin les lit toutes" do
    membre = users(:two) # simple membre de wallonie
    InterfaceGrant.create!(user: membre, interface: "administratio", hub: @hub)
    de_l_admin = @hub.mileage_claims.create!(user: @user, kilometers: 120, period: "01/2026", structure: @structure)
    supprimee_admin = @hub.mileage_claims.create!(user: @user, kilometers: 80, period: "02/2026", structure: @structure)
    supprimee_admin.destroy!
    du_membre = @hub.mileage_claims.create!(user: membre, kilometers: 40, period: "01/2026", structure: @structure)
    supprimee_membre = @hub.mileage_claims.create!(user: membre, kilometers: 30, period: "02/2026", structure: @structure)
    supprimee_membre.destroy!
    tous = [ de_l_admin, supprimee_admin, du_membre, supprimee_membre ].map(&:id).sort
    a_lui = [ du_membre, supprimee_membre ].map(&:id).sort
    v2 = -> { response.parsed_body.dig("administratif_journal", "evenements").map { |e| e.dig("piece", "id") }.uniq.sort }
    v1 = -> { response.parsed_body["events"].select { |e| e["auditable_type"] == "MileageClaim" }.map { |e| e["auditable_id"] }.uniq.sort }

    get "#{URL}/journal", params: { type: "MileageClaim" }
    assert_equal tous, v2.call, "l'admin lit toutes les notes"
    get "/api/v1/administratio/journal", headers: bearer(@user, %w[administratio]), params: { auditable_type: "MileageClaim" }
    assert_equal tous, v1.call

    sign_out
    sign_in_as membre
    post switch_hub_path(@hub)
    get "#{URL}/journal", params: { type: "MileageClaim" }
    assert_response :success
    assert_equal a_lui, v2.call, "le membre ne lit que les siennes, supprimées comprises"
    get "#{URL}/journal"
    assert_not response.parsed_body.dig("administratif_journal", "evenements").any? { |e| e.dig("piece", "type") == "MileageClaim" && a_lui.exclude?(e.dig("piece", "id")) }
    attendu = FinanceAuditEvent.where(hub: @hub).where.not(auditable_type: "MileageClaim").count +
      FinanceAuditEvent.where(hub: @hub, auditable_type: "MileageClaim", auditable_id: a_lui).count
    assert_equal attendu, response.parsed_body.dig("administratif_journal", "total")

    jeton = bearer(membre, %w[administratio])
    get "/api/v1/administratio/journal", headers: jeton
    assert_equal a_lui, v1.call
    autre = FinanceAuditEvent.where(hub: @hub, auditable_type: "MileageClaim", auditable_id: [ de_l_admin.id, supprimee_admin.id ])
    assert_operator autre.count, :>=, 3
    autre.each do |ev|
      get "/api/v1/administratio/journal/#{ev.id}", headers: jeton
      assert_response :not_found, "#{ev.action} ##{ev.auditable_id}"
    end
    mien = FinanceAuditEvent.find_by!(hub: @hub, auditable_type: "MileageClaim", auditable_id: supprimee_membre.id, action: "deleted")
    get "/api/v1/administratio/journal/#{mien.id}", headers: jeton
    assert_response :success
  end

  test "les réglages s'ouvrent en v2 depuis la barre" do
    get "#{URL}/structures"
    reglages = response.parsed_body.dig("administratif_structures", "barre", "reglages")
    assert_match %r{\A/app/administration/structures\?}, reglages.find { |e| e["cle"] == "structures" }["url"]
    assert_match %r{\A/app/administration/categories\?}, reglages.find { |e| e["cle"] == "finance_categories" }["url"]
  end
end
