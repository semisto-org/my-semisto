require "application_system_test_case"

# #404 — icône de rapprochement, fiche de la pièce (modale + page pleine), colonne
# TVA et filtre par pôle sur les listes Dépenses / Recettes.
class AdministratioExpenseDetailTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @account = CashAccount.create!(hub: @hub, name: "Compte courant", kind: "bank")
    @plain = @hub.expenses.create!(name: "Terreau bio 40L", supplier: "Delbard", amount_excl_vat_euros: "100",
                                   vat_rate: "21", category: "Matériel", status: "processing",
                                   payment_type: "bank_transfer", invoice_date: Date.current - 3,
                                   expense_type: "merchandise")
  end

  # Une pièce soldée par UN mouvement : icône verte sans compteur, badge « Soldée ».
  test "icône verte et modale pour une dépense rapprochée d'un seul mouvement" do
    tx = @account.transactions.create!(amount_cents: -12_100, date: Date.current, source: "manual",
                                       memo: "VIREMENT DELBARD FACT 2026-114", currency: "EUR")
    tx.reconcile_with!(@plain)

    sign_in_as @user
    visit administratio_expenses_path
    assert_selector "[data-testid=expense-reconciled-yes]"
    assert_no_selector "[data-testid=expense-reconciled-count]"

    find("[data-testid=expense-row]", text: "Terreau bio 40L").find("[data-testid=expense-open]").click
    assert_selector "[data-testid=expense-detail-modal]"
    within "[data-testid=expense-detail-modal]" do
      assert_text "Terreau bio 40L"
      assert_text "121,00 €"                                  # TTC de la pièce
      assert_text "VIREMENT DELBARD FACT 2026-114"            # communication bancaire
      assert_text Date.current.strftime("%d/%m/%Y")
      assert_text I18n.t("administratio.filters.settled")
      assert_selector "[data-testid=document-transaction]", count: 1
    end
    screenshot_responsive("administratio-depense-fiche-modale")
  end

  # Paiement en tranches : deux mouvements, compteur ×2 et badge « partielle » tant
  # que le total rapproché n'atteint pas le TTC.
  test "compteur et badge partiel pour une dépense soldée en deux fois" do
    2.times do |i|
      tx = @account.transactions.create!(amount_cents: -5_000, date: Date.current - i, source: "manual",
                                         memo: "ACOMPTE #{i + 1}", currency: "EUR")
      tx.reconcile_with!(@plain)
    end

    sign_in_as @user
    visit administratio_expenses_path
    assert_selector "[data-testid=expense-reconciled-count]", text: "×2"

    find("[data-testid=expense-row]", text: "Terreau bio 40L").find("[data-testid=expense-open]").click
    within "[data-testid=expense-detail-modal]" do
      assert_selector "[data-testid=document-transaction]", count: 2
      assert_text I18n.t("administratio.filters.partially_reconciled")
      # 100,00 € rapprochés sur 121,00 € de TTC.
      assert_selector "[data-testid=document-reconciled-total]", text: "100,00"
    end
  end

  test "une dépense sans rapprochement affiche l'icône grise et une fiche vide" do
    sign_in_as @user
    visit administratio_expenses_path
    assert_selector "[data-testid=expense-reconciled-no]"
    find("[data-testid=expense-row]", text: "Terreau bio 40L").find("[data-testid=expense-open]").click
    within "[data-testid=expense-detail-modal]" do
      assert_selector "[data-testid=document-no-transaction]"
      assert_no_selector "[data-testid=document-reconcile-badge]"
    end
  end

  # Avec justificatif : la pièce dans la fiche du panneau ; à partir de deux
  # pièces, des onglets passent de l'une à l'autre.
  test "une dépense avec justificatifs les montre dans le panneau, avec des onglets" do
    @plain.documents.attach(io: file_fixture("facture.png").open, filename: "facture-delbard.png", content_type: "image/png")
    @plain.documents.attach(io: file_fixture("document.pdf").open, filename: "preuve-paiement.pdf", content_type: "application/pdf")

    sign_in_as @user
    visit administratio_expenses_path
    find("[data-testid=expense-row]", text: "Terreau bio 40L").find("[data-testid=expense-open]").click
    within "[data-testid=expense-detail-modal]" do
      assert_selector "[data-testid=expense-detail-document] [data-testid=document-viewer-image]"
      assert_text "facture-delbard.png"
      assert_text "121,00 €"
      assert_selector "[data-testid=document-viewer-tab]", count: 2
      assert_no_selector "[data-testid=document-viewer-pdf]"  # la 2e pièce attend son onglet
    end
    screenshot_responsive("administratio-depense-fiche-document")

    within "[data-testid=expense-detail-modal]" do
      all("[data-testid=document-viewer-tab]").last.click
      assert_selector "[data-testid=document-viewer-pdf]"
      assert_text "preuve-paiement.pdf"
      assert_no_selector "[data-testid=document-viewer-image]"
    end

    # PR 4 — panneau latéral : collé au bord droit, 40 rem au plus, le
    # justificatif DANS la fiche.
    assert_panneau_a_droite("expense-detail-modal")
    assert_selector "[data-testid=expense-detail-modal] [data-testid=expense-detail-document]"
  end

  test "le panneau reste ouvert d'une rangée à l'autre, J / K passent à la pièce voisine, Échap referme" do
    autre = @hub.expenses.create!(name: "Outils de taille", supplier: "Leborgne", amount_excl_vat_euros: "50",
                                  vat_rate: "21", status: "processing", payment_type: "bank_transfer",
                                  invoice_date: Date.current - 10, expense_type: "merchandise")
    sign_in_as @user
    visit administratio_expenses_path
    find("[data-testid=expense-row]", text: "Terreau bio 40L").find("[data-testid=expense-open]").click
    assert_selector "[data-testid=expense-detail-name]", text: "Terreau bio 40L"
    assert_panneau_a_droite("expense-detail-modal")
    assert_selector "[data-testid=fiche-sans-justificatif]"
    assert_selector "tr[aria-current=true]", text: "Terreau bio 40L"
    assert_equal @plain.id.to_s, evaluate_script("new URL(location.href).searchParams.get('piece')")

    # La liste reste vivante : un clic sur une autre rangée remplace la fiche.
    find("[data-testid=expense-row]", text: "Outils de taille").find("td", match: :first).click
    assert_selector "[data-testid=expense-detail-name]", text: "Outils de taille"
    assert_selector "tr[aria-current=true]", text: "Outils de taille"

    find("body").send_keys("k")
    assert_selector "[data-testid=expense-detail-name]", text: "Terreau bio 40L"
    find("body").send_keys("j")
    assert_selector "[data-testid=expense-detail-name]", text: "Outils de taille"
    assert_equal autre.id.to_s, evaluate_script("new URL(location.href).searchParams.get('piece')")

    find("body").send_keys(:escape)
    assert_no_selector "[data-testid=expense-detail-modal]"
    assert_nil evaluate_script("new URL(location.href).searchParams.get('piece')")
    assert_no_selector "tr[aria-current=true]"
  end

  test "?piece= rouvre le panneau au chargement" do
    sign_in_as @user
    visit administratio_expenses_path(piece: @plain.id)
    assert_selector "[data-testid=expense-detail-modal] [data-testid=expense-detail-name]", text: "Terreau bio 40L"
    assert_selector "tr[aria-current=true]", text: "Terreau bio 40L"
  end

  test "sur mobile, le panneau prend tout l'écran sans déborder" do
    sign_in_as @user
    en_mobile do
      visit administratio_expenses_path
      find("[data-testid=expense-row]", text: "Terreau bio 40L").find("[data-testid=expense-open]").click
      assert_selector "[data-testid=expense-detail-modal] [data-testid=modal-close]"
      largeur = evaluate_script("document.querySelector('[data-testid=expense-detail-modal]').getBoundingClientRect().width")
      assert_in_delta evaluate_script("window.innerWidth"), largeur, 1
      assert_equal 0, evaluate_script("(() => { const d = document.querySelector('[data-testid=expense-detail-modal]'); return d.scrollWidth - d.clientWidth })()")
      find("[data-testid=modal-close]").click
      assert_no_selector "[data-testid=expense-detail-modal]"
    end
  end

  # Dégradé sans JS : l'URL directe rend une page pleine utilisable.
  test "l'URL directe d'une dépense rend une page pleine" do
    sign_in_as @user
    visit administratio_expense_path(@plain)
    assert_selector "[data-testid=expense-detail-page]"
    assert_no_selector "[data-testid=expense-detail-modal]"
    assert_text "Terreau bio 40L"
    assert_text I18n.t("administratio.filters.back_to_list")
    screenshot_responsive("administratio-depense-fiche-page")
  end

  # Colonne TVA : mono-taux tel quel, multi-taux = taux distincts croissants + pastille.
  test "la colonne TVA affiche le taux unique et les taux distincts d'une pièce multi-taux" do
    multi = @hub.expenses.create!(name: "Facture mixte", amount_excl_vat_euros: "0", vat_rate: "21",
                                   status: "processing", payment_type: "bank_transfer",
                                   invoice_date: Date.current, expense_type: "services_and_goods",
                                   lines_attributes: [
                                     { label: "Services", amount_euros: "100", vat_rate: "21" },
                                     { label: "Biens", amount_euros: "50", vat_rate: "6" },
                                     { label: "Transport", amount_euros: "10", vat_rate: "12" }
                                   ])
    assert multi.reload.multi_rate?

    sign_in_as @user
    visit administratio_expenses_path
    within "[data-testid=expenses-table]" do
      assert_selector "[data-testid=expense-vat-cell]", text: "21 %"         # la pièce mono-taux
      assert_selector "[data-testid=expense-vat-cell]", text: "6 + 12 + 21 %" # taux distincts, croissants
      assert_selector "[data-testid=expense-vat-multi]", text: I18n.t("administratio.filters.vat_multi")
    end
    screenshot_responsive("administratio-depenses-colonne-tva")
  end

  # Filtre par pôle : porte sur la source de vérité multi-pôles (#386), et se
  # combine avec la recherche et le statut.
  test "filtrer les dépenses par pôle" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
    @plain.update!(pole_ids: [ academy.id, nursery.id ])
    @hub.expenses.create!(name: "Facture pépinière seule", amount_excl_vat_euros: "40", vat_rate: "6",
                          status: "processing", payment_type: "bank_transfer", invoice_date: Date.current,
                          expense_type: "merchandise", pole_ids: [ nursery.id ])

    sign_in_as @user
    visit administratio_expenses_path
    select "Academy", from: "pole_id"
    # La dépense multi-pôles sort sur N'IMPORTE LEQUEL de ses pôles ; l'autre non.
    assert_text "Terreau bio 40L"
    assert_no_text "Facture pépinière seule"
    within "tfoot [data-testid=expenses-footer-total_incl_vat]" do
      assert_text "121,00" # totaux du pied recalculés sur le filtre
    end
    screenshot_responsive("administratio-depenses-filtre-pole")

    select "Pépinière-école", from: "pole_id"
    assert_text "Facture pépinière seule"
    assert_text "Terreau bio 40L"
  end

  # Miroir recettes : icône, modale et colonne TVA.
  test "icône, fiche et colonne TVA sur les recettes" do
    revenue = @hub.revenues.create!(name: "Formation Sol Vivant", amount_excl_vat_euros: "200", vat_rate: "0",
                                    status: "confirmed", payment_method: "bank_transfer", date: Date.current)
    revenue.documents.attach(io: file_fixture("document.pdf").open, filename: "facture-sol-vivant.pdf", content_type: "application/pdf")
    tx = @account.transactions.create!(amount_cents: 20_000, date: Date.current, source: "manual",
                                       memo: "PAIEMENT INSCRIPTION SOL VIVANT", currency: "EUR")
    tx.reconcile_with!(revenue)

    sign_in_as @user
    visit administratio_revenues_path
    assert_selector "[data-testid=revenue-reconciled-yes]"
    assert_selector "[data-testid=revenue-vat-cell]", text: "0 %"

    find("[data-testid=revenue-row]", text: "Formation Sol Vivant").find("[data-testid=revenue-open]").click
    assert_selector "[data-testid=revenue-detail-modal]"
    assert_panneau_a_droite("revenue-detail-modal")
    assert_selector "[data-testid=revenue-detail-document] [data-testid=document-viewer-pdf]"
    assert_no_selector "[data-testid=document-viewer-tab]" # une seule pièce : pas d'onglets
    within "[data-testid=revenue-detail-modal]" do
      assert_text "PAIEMENT INSCRIPTION SOL VIVANT"
      assert_text I18n.t("administratio.filters.settled")
    end
    screenshot_responsive("administratio-recette-fiche-modale")
  end

  private

  def assert_panneau_a_droite(testid)
    rect = evaluate_script("(() => { const r = document.querySelector('[data-testid=#{testid}]').getBoundingClientRect(); return [r.right, r.width] })()")
    assert_in_delta evaluate_script("window.innerWidth"), rect[0], 1
    assert_operator rect[1], :<=, 40 * 16
  end
end
