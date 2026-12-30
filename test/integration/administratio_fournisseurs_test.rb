require "test_helper"

# 2026-10-21 (Michael) — Administratif › Fournisseurs : le répertoire, la page
# d'un fournisseur (contact ou nom tapé), et le nom cliquable dans les listes.
class AdministratioFournisseursTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @notion = @hub.contacts.create!(kind: "organisation", organisation_name: "Notion Labs")
  end

  def depense(nom, supplier: "", contact: nil, euros: 100, status: "paid", date: Date.new(2026, 3, 10), vat: "21")
    @hub.expenses.create!(name: nom, supplier: supplier, supplier_contact: contact, amount_excl_vat_euros: euros.to_s,
                          vat_rate: vat, status: status, payment_type: "bank_transfer", invoice_date: date)
  end

  # 2026-12-10 : la page d'UN fournisseur (`suppliers#show`, `#par_nom`) est le tiroir de l'écran React. Ses
  # lectures (dépenses par contact ET par nom tapé, recettes, détail par année et par trimestre, à payer et
  # justificatifs, nom tapé sans fiche, mouvements à rapprocher) sont prouvées par
  # `api_my_administratif_fournisseurs_test.rb` et `Fournisseurs.test.tsx` ; la redirection (exercice, structure,
  # 404 d'un autre hub, panneau Turbo Frame servi) par `redirections_react_test.rb`.
  test "la page d'un fournisseur renvoie au tiroir React, le contact d'un nom unique y mène aussi" do
    depense("Billet", supplier: "SNCB")
    get par_nom_administratio_fournisseurs_path(nom: "sncb")
    assert_redirected_to "/app/administration/suppliers?fiscal_year=#{Date.current.year}&name=sncb"

    get par_nom_administratio_fournisseurs_path(nom: "Notion Labs")
    assert_redirected_to administratio_fournisseur_path(@notion)
    get administratio_fournisseur_path(@notion, annee: "")
    assert_redirected_to "/app/administration/suppliers?contact=#{@notion.id}&fiscal_year=tous"
  end

  # 2026-12-10 : la LISTE (`suppliers#index`) est l'écran React. Ses lectures sont prouvées par
  # `api_my_administratif_fournisseurs_test.rb` (la donnée que l'écran lit) et `Fournisseurs.test.tsx` (l'écran) :
  #   · contact et nom tapé sur une seule ligne, le plus lourd en tête, recherche
  #       → « le répertoire regroupe le contact et son nom tapé, le plus lourd en tête… »
  #   · montants HTVA, totaux du pied, tri de chaque colonne
  #       → « montants HTVA, pied de totaux, et chaque tri de colonne… »
  #   · filtre multi-rôles → « le filtre rôles accepte plusieurs rôles à la fois… »
  #   · membre cotisant et portefeuille Semos → « membre cotisant et portefeuille Semos, lus pour chaque contact »
  #   · pas de pagination, colonnes choisies par personne → « sans pagination : tout le répertoire… »
  # La redirection (filtres, rôles, structure et contact du hub seulement) l'est par `redirections_react_test.rb`.
  test "la liste des fournisseurs mène à l'écran React avec ses filtres" do
    get administratio_fournisseurs_path(annee: "", q: "goog", roles: %w[client les_deux], tri: "derniere", sens: "asc", piece: @notion.id)
    assert_redirected_to "/app/administration/suppliers?contact=#{@notion.id}&direction=asc&fiscal_year=tous&q=goog&sort=derniere&roles%5B%5D=client&roles%5B%5D=les_deux"
  end

  test "un contact d'un autre hub reste introuvable" do
    autre = Hub.where.not(id: @hub.id).first.contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    get administratio_fournisseur_path(autre)
    assert_response :not_found
  end

  # Le geste (édition en ligne d'une dépense depuis une page sans colonne Fournisseur, `sans_fournisseur`) est
  # celui des listes v1 qui restent servies : la page d'un fournisseur n'existe plus en v1, le tiroir React ne
  # montre jamais cette colonne.
  test "l'édition en ligne d'une catégorie avec sans_fournisseur ne remet pas la colonne Fournisseur" do
    ex = depense("Abonnement", contact: @notion)
    patch champ_administratio_expense_path(ex), params: { field: "category", value: "Logiciels", sans_fournisseur: "1" }, as: :turbo_stream
    assert_response :success
    assert_no_match "expense-supplier-link", response.body
  end
end
