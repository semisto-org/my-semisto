require "application_system_test_case"

# Administratio (finances) inc. 2 — dépenses. Rendu + capture PR.
class AdministratioExpensesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @hub.expenses.create!(name: "Terreau bio 40L ×20", supplier: "Jardinerie Delbard", amount_excl_vat_euros: "240", vat_rate: "6", category: "Matériel", status: "paid", payment_type: "bank_transfer", invoice_date: Date.current - 2, expense_type: "merchandise")
    @hub.expenses.create!(name: "Honoraires comptable", supplier: "Fiduciaire Namur", amount_excl_vat_euros: "450", vat_rate: "21", category: "Administratif", status: "ready_for_payment", payment_type: "bank_transfer", invoice_date: Date.current - 5, expense_type: "services_and_goods")
    @hub.expenses.create!(name: "Pain pour l'atelier", supplier: "Boulangerie Dupont", amount_excl_vat_euros: "18", vat_rate: "6", category: "Alimentation", status: "paid", payment_type: "cash", invoice_date: Date.current, expense_type: "services_and_goods")
  end

  test "la liste des dépenses rend le filtre, le tableau et ses totaux" do
    sign_in_as @user
    visit administratio_expenses_path
    assert_no_selector "[data-testid=expenses-totals]"
    assert_selector "[data-testid=expenses-table]"
    assert_selector "[data-testid=administratio-tab-expenses][aria-current=page]"
    assert_text "Honoraires comptable"
    assert_text "Espèces"
    # Colonnes : date jj/mm/AAAA, pôle, projet, justificatif (grisé si absent).
    assert_text Date.current.strftime("%d/%m/%Y")
    assert_selector "th", text: /pôle/i
    assert_selector "th", text: /projet/i
    assert_selector "[data-testid=expense-document-no]", minimum: 1
    screenshot_responsive("administratio-depenses")
  end

  # #389 — plusieurs justificatifs : les deux sont listés, on en retire un.
  # Administratif façon Stripe, PR 3 — l'en-tête du tableau reste collé sous la
  # barre du haut (h-14 = 56 px) quand on descend la liste.
  test "l'en-tête du tableau des dépenses reste collé sous la barre du haut" do
    27.times { |i| @hub.expenses.create!(name: "Pièce #{i}", amount_excl_vat_euros: "10", vat_rate: "0", status: "paid", payment_type: "bank_transfer", invoice_date: Date.current) }
    sign_in_as @user
    page.driver.browser.manage.window.resize_to(1440, 900)
    visit administratio_expenses_path
    assert_selector "[data-testid=expense-row]", minimum: 27 # 100 par page : tout tient sur une
    page.execute_script("window.scrollTo(0, 600)")
    sleep 0.2
    top = page.evaluate_script("document.querySelector('[data-testid=expenses-table] thead th').getBoundingClientRect().top")
    assert_in_delta 56, top, 1
  end

  # Au téléphone, le tableau défile dans son cadre : la page, elle, ne déborde
  # pas (un enfant `absolute` — un `sr-only` — s'échappait d'un cadre non positionné).
  test "au téléphone, le tableau des dépenses ne fait pas déborder la page" do
    sign_in_as @user
    visit administratio_expenses_path
    en_mobile do
      visit administratio_expenses_path
      assert_selector "[data-testid=expenses-table]"
      assert_equal 0, page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
    end
  end

  test "joindre deux justificatifs puis en retirer un" do
    expense = @hub.expenses.first
    %w[facture.pdf preuve-paiement.pdf].each do |name|
      expense.documents.attach(io: File.open(Rails.root.join("test/fixtures/files/document.pdf")),
                               filename: name, content_type: "application/pdf")
    end
    sign_in_as @user
    visit edit_administratio_expense_path(expense)
    assert_selector "[data-testid=finance-document-item]", count: 2
    assert_text "facture.pdf"
    assert_text "preuve-paiement.pdf"
    assert_selector "[data-testid=document-preview-tab]", count: 2
    screenshot_responsive("administratio-depense-justificatifs-multiples")

    within all("[data-testid=finance-document-item]").first do
      accept_confirm { click_link I18n.t("administratio.documents.remove") }
    end
    assert_selector "[data-testid=finance-document-item]", count: 1
    assert_equal [ "preuve-paiement.pdf" ], expense.reload.documents.attachments.map { |a| a.filename.to_s }
  end

  test "l'édition d'une dépense affiche l'aperçu du justificatif à droite" do
    expense = @hub.expenses.first
    expense.document.attach(io: File.open(Rails.root.join("test/fixtures/files/document.pdf")), filename: "facture.pdf", content_type: "application/pdf")
    sign_in_as @user
    visit edit_administratio_expense_path(expense)
    assert_selector "[data-testid=expense-document-preview]"
    assert_selector "[data-testid=expense-document-preview] iframe"
    assert_text "facture.pdf"
    # Régression #389→ : la liste des pièces ne doit PAS casser le form (button_to
    # imbriqué) — le bouton Enregistrer reste rattaché au formulaire et soumet.
    assert page.evaluate_script("document.querySelector('[data-testid=expense-submit]').form === document.querySelector('[data-testid=expense-form]')")
    js_submit "[data-testid=expense-submit]"
    assert_text I18n.t("flash.administratio_expenses.updated")
    screenshot_responsive("administratio-depense-justificatif")
  end

  test "l'édition d'une dépense sans justificatif n'affiche pas d'aperçu" do
    sign_in_as @user
    visit edit_administratio_expense_path(@hub.expenses.first)
    assert_no_selector "[data-testid=expense-document-preview]"
  end

  # Arrondi TVA (2026-10-20) — saisie TVA comprise : l'aperçu et la pièce gardent
  # 100,00 € TTC (le chemin HT donnait 99,99 €), et la bascule convertit le montant.
  test "saisir une dépense TVA comprise garde le TTC au cent" do
    sign_in_as @user
    visit new_administratio_expense_path
    js_fill "expense[name]", "Graines TVAC"
    find("label", text: I18n.t("administratio.finance_amount.ttc"), exact_text: true).click
    js_fill "expense[amount_euros]", "100"
    select "21 %", from: "expense[vat_rate]"
    within("[data-testid=expense-computed]") { assert_text "HT 82,64 €" ; assert_text "TTC 100,00 €" }
    find("label", text: I18n.t("administratio.finance_amount.ht"), exact_text: true).click
    assert_equal "82,64", find_field("expense[amount_euros]").value
    find("label", text: I18n.t("administratio.finance_amount.ttc"), exact_text: true).click
    assert_equal "99,99", find_field("expense[amount_euros]").value # l'écart du chemin HT, visible
    js_fill "expense[amount_euros]", "100"
    js_submit "[data-testid=expense-submit]"
    assert_text "Graines TVAC"
    expense = @hub.expenses.find_by(name: "Graines TVAC")
    assert expense.vat_included?
    assert_equal [ 8_264, 1_736, 10_000 ], [ expense.amount_excl_vat_cents, expense.vat_cents, expense.total_incl_vat_cents ]
  end

  test "ventiler une dépense sur deux projets depuis le formulaire" do
    p1 = @hub.projects.create!(name: "Jardin communal", kind: "circle", creator: @user, status: "active")
    p2 = @hub.projects.create!(name: "Cursus 2026", kind: "academy", creator: @user, status: "active")
    sign_in_as @user
    visit new_administratio_expense_path
    js_fill "expense[name]", "Semences partagées"
    js_fill "expense[amount_euros]", "100"
    within "[data-testid=expense-allocations]" do
      click_button I18n.t("administratio.expenses.add_allocation")
      assert_selector "[data-testid=allocation-row]", count: 1
      click_button I18n.t("administratio.expenses.add_allocation")
      assert_selector "[data-testid=allocation-row]", count: 2
      # Le projet se choisit dans le champ projet partagé (recherche, groupes
      # par TYPE de projet) — plus un <select> natif à plat (2026-10-20).
      rows = all("[data-testid=allocation-row]")
      rows[0].find("[data-testid=allocation-project-button]").click
      within rows[0].find("[data-testid=allocation-project-list]") do
        # Groupes au libellé du type, triés : « Formation » avant « Standard ».
        titres = all("[data-group-header]").map(&:text)
        assert_equal [ I18n.t("enums.project_kind.academy"), I18n.t("enums.project_kind.circle") ].map(&:upcase),
                     titres.map(&:upcase)
      end
      rows[0].find("[data-testid=allocation-project-search]").send_keys("jardin", :enter)
      assert_equal "Jardin communal", rows[0].find("[data-testid=allocation-project-label]").text
      rows[0].find("[data-testid=allocation-amount]").fill_in with: "60"
      rows[1].find("[data-testid=allocation-project-button]").click
      rows[1].find("[data-testid=allocation-project-search]").send_keys("cursus", :enter)
      assert_equal "Cursus 2026", rows[1].find("[data-testid=allocation-project-label]").text
      rows[1].find("[data-testid=allocation-amount]").fill_in with: "40"
    end
    js_submit "[data-testid=expense-submit]"
    assert_text "Semences partagées"
    expense = @hub.expenses.find_by(name: "Semences partagées")
    assert_equal [ [ p1.id, 6000 ], [ p2.id, 4000 ] ].sort,
                 expense.allocations.pluck(:project_id, :amount_cents).sort
    assert_text "Jardin communal, Cursus 2026" # colonne Projet de la liste
    screenshot_responsive("administratio-depense-ventilation")
  end

  # #390 — typeahead fournisseur : recherche, sélection, création à la volée.
  test "rechercher un fournisseur et le sélectionner depuis le typeahead" do
    contact = @hub.contacts.create!(kind: "organisation", organisation_name: "SPRL Verger des Saveurs")
    sign_in_as @user
    visit new_administratio_expense_path
    js_fill "expense[name]", "Achat de plants"
    js_fill "expense[amount_euros]", "50"

    chercher_un_contact! "verger"
    assert_selector "[data-testid=contact-picker-option]", text: "SPRL Verger des Saveurs"
    find("[data-testid=contact-picker-option]", text: "SPRL Verger des Saveurs").click

    js_submit "[data-testid=expense-submit]"
    assert_text "Achat de plants"
    assert_equal contact.id, @hub.expenses.find_by(name: "Achat de plants").supplier_contact_id
    screenshot_responsive("administratio-depense-typeahead-fournisseur")
  end

  test "créer un fournisseur à la volée depuis le formulaire de dépense" do
    sign_in_as @user
    visit new_administratio_expense_path
    js_fill "expense[name]", "Location broyeur"
    js_fill "expense[amount_euros]", "80"

    chercher_un_contact! "Pépinière du Bois"
    assert_selector "[data-testid=contact-picker-create]"
    find("[data-testid=contact-picker-create]").click
    # create() est asynchrone (fetch POST) : attendre que pick() ait posé la
    # sélection avant de soumettre, sinon le champ part vide.
    deadline = Time.now + 8
    loop do
      value = page.evaluate_script("document.querySelector('select[name=\"expense[supplier_contact_id]\"]').value")
      break if value.present?
      if Time.now > deadline
        results = page.evaluate_script("document.querySelector('[data-testid=contact-picker-input]').closest('[data-controller]').outerHTML.slice(0, 400)")
        flunk "pick() jamais appliqué — contact en base: #{Contact.count}, picker: #{results}"
      end
      sleep 0.2
    end

    js_submit "[data-testid=expense-submit]"
    assert_text "Location broyeur"
    created = @hub.contacts.find_by(organisation_name: "Pépinière du Bois")
    assert_not_nil created
    assert_equal created.id, @hub.expenses.find_by(name: "Location broyeur").supplier_contact_id
  end

  test "cocher deux pôles depuis le formulaire affiche deux badges en liste" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
    sign_in_as @user
    visit new_administratio_expense_path
    js_fill "expense[name]", "Substrat de bouturage"
    js_fill "expense[amount_euros]", "120"
    within "[data-testid=expense-poles]" do
      check "Academy"
      check "Pépinière-école"
    end
    js_submit "[data-testid=expense-submit]"
    assert_text "Substrat de bouturage"
    expense = @hub.expenses.find_by(name: "Substrat de bouturage")
    assert_equal [ academy.id, nursery.id ].sort, expense.poles.pluck(:id).sort
    assert_equal academy.id, expense.pole_id # miroir déprécié = 1er pôle
    within "[data-testid=expenses-table]" do
      assert_selector "[data-testid=expense-pole]", text: "Academy"
      assert_selector "[data-testid=expense-pole]", text: "Pépinière-école"
    end
    screenshot_responsive("administratio-depense-poles")
  end

  test "le champ Notes garde le focus au clic (Lexxy, #730)" do
    sign_in_as @user
    visit edit_administratio_expense_path(@hub.expenses.first)
    editor = find("lexxy-editor [contenteditable]")
    editor.click
    # Le bug historique (éditeur dans un <label>) redirigeait le focus ailleurs
    # dès le clic : on vérifie que l'élément actif RESTE la zone d'édition. (La
    # saisie clavier réelle est flaky en headless — on ne teste que le focus.)
    assert page.evaluate_script("document.activeElement && document.activeElement.closest('lexxy-editor') !== null")
  end

  test "créer une dépense depuis le formulaire" do
    sign_in_as @user
    visit new_administratio_expense_path
    js_fill "expense[name]", "Location broyeur"
    js_fill "expense[supplier]", "Loxam"
    js_fill "expense[amount_euros]", "120"
    select I18n.t("administratio.expenses.vat_label.exempt"), from: "expense[vat_rate]"
    js_submit "[data-testid=expense-submit]"
    assert_text "Location broyeur"
    screenshot_responsive("administratio-depense-form")
  end

  test "l'aperçu TVA/TTC se met à jour en direct pendant la saisie" do
    sign_in_as @user
    visit new_administratio_expense_path
    fill_in "expense[amount_euros]", with: "100"
    select "21 %", from: "expense[vat_rate]"
    within "[data-testid=expense-computed]" do
      assert_text "121,00" # TTC = 100 + 21 % (calcul JS en direct)
    end
  end

  test "encoder une dépense multi-taux avec taux intracom explicite" do
    sign_in_as @user
    visit new_administratio_expense_path
    js_fill "expense[name]", "Facture mixte NL"
    select "Intra-UE", from: "expense[billing_zone]"
    select "6 %", from: "expense[eu_vat_rate]"
    find("[data-testid=expense-lines] summary").click
    click_button I18n.t("administratio.expenses.add_line")
    assert_selector "[data-testid=expense-line-row]", count: 1
    click_button I18n.t("administratio.expenses.add_line")
    assert_selector "[data-testid=expense-line-row]", count: 2
    # #1350 — chaque saisie refait son `all(…)` SOUS la reprise partagée : garder
    # les trois collections dans des variables, puis les consommer six
    # instructions plus loin, c'est exactement la capture périmable que #1344 a
    # nommée — et le tableau des lignes est re-rendu à chaque `input`.
    saisir_ligne! 0, "Biens", "100"
    all("[data-testid=expense-line-rate]")[0].select "Intracom"
    saisir_ligne! 1, "Services", "40"
    all("[data-testid=expense-line-rate]")[1].select "Intracom"
    # Aperçu temps réel : les lignes font foi (badge visible, TTC sommé).
    assert_selector "[data-finance-amount-target=multiBadge]", visible: :visible
    within "[data-testid=expense-computed]" do
      assert_text "140,00" # HT 100 + 40 des lignes (intracom → TVA 0), TTC = 140,00 €
    end
    js_submit "[data-testid=expense-submit]"
    assert_text "Facture mixte NL"
    e = Expense.find_by(name: "Facture mixte NL")
    assert e.multi_rate?
    assert_equal 14_000, e.amount_excl_vat_cents
    assert_equal 840, e.eu_vat_cents # 6 % notionnel sur 140 € HT
  end

  private

  # #1350 — LA CAPTURE VIT SOUS LA REPRISE. Le champ du typeahead n'a ni `name`
  # ni `id` (`shared/_contact_picker`), donc `js_fill` — qui passe par
  # `find_field` — ne l'atteint pas ; le geste reste écrit ici, mais le `find`
  # est DANS le bloc et se refait si le panneau du picker a remplacé le champ.
  # On n'émet QUE `input`, comme avant : `change` déclencherait un second tour
  # de recherche que ce banc n'observe pas.
  def chercher_un_contact!(texte)
    sur_le_noeud_vivant!("champ du typeahead fournisseur") do
      page.execute_script(
        "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles: true}))",
        find("[data-testid=contact-picker-input]"), texte
      )
    end
  end

  # Idem pour une ligne de ventilation : l'index est stable, le NŒUD ne l'est pas.
  def saisir_ligne!(index, libelle, montant)
    { "expense-line-label" => libelle, "expense-line-amount" => montant }.each do |testid, valeur|
      sur_le_noeud_vivant!("#{testid} de la ligne #{index}") do
        page.execute_script(
          "arguments[0].value = arguments[1]; arguments[0].dispatchEvent(new Event('input', {bubbles:true}))",
          all("[data-testid=#{testid}]")[index], valeur
        )
      end
    end
  end
end
