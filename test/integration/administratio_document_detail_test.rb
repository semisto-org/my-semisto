require "test_helper"

# #404 — icône de rapprochement dans les listes, fiche de la pièce (modale turbo-frame
# + page pleine), colonne « Taux TVA » et filtre par pôle des dépenses.
class AdministratioDocumentDetailTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @account = CashAccount.create!(hub: @hub, name: "Compte courant", kind: "bank")
    @expense = @hub.expenses.create!(name: "Terreau bio 40L", supplier: "Delbard",
                                     amount_excl_vat_euros: "100", vat_rate: "21", category: "Matériel",
                                     status: "processing", payment_type: "bank_transfer",
                                     invoice_date: Date.current - 3, expense_type: "merchandise")
  end

  def reconcile(document, cents, memo)
    tx = @account.transactions.create!(amount_cents: cents, date: Date.current, source: "manual",
                                       memo: memo, currency: "EUR")
    tx.reconcile_with!(document)
    tx
  end

  # ── Icône de rapprochement dans la liste ─────────────────────────────────
  test "l'icône de rapprochement est grise tant que la pièce n'est pas rapprochée" do
    get administratio_expenses_path
    assert_response :success
    assert_select "[data-testid=expense-reconciled-no]"
    assert_select "[data-testid=expense-reconciled-yes]", false
  end

  test "l'icône passe au vert et porte un compteur au-delà d'un mouvement" do
    reconcile(@expense, -5_000, "ACOMPTE 1")
    get administratio_expenses_path
    assert_select "[data-testid=expense-reconciled-yes]"
    assert_select "[data-testid=expense-reconciled-count]", false # un seul mouvement : pas de compteur

    reconcile(@expense, -7_100, "SOLDE")
    get administratio_expenses_path
    assert_select "[data-testid=expense-reconciled-count]", text: "×2"
  end

  # Le préchargement par lot doit tenir le nombre de requêtes CONSTANT quel que
  # soit le nombre de lignes : c'est la garantie anti-N+1 (un `find_by` par ligne
  # ferait croître le compte avec les pièces).
  test "la liste ne fait pas de requête par ligne pour l'état de rapprochement" do
    reconcile(@expense, -12_100, "VIREMENT")
    queries = ->(&blk) {
      count = 0
      sub = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
        count += 1 unless payload[:name].to_s.in?([ "SCHEMA", "TRANSACTION" ]) || payload[:cached]
      end
      blk.call
      ActiveSupport::Notifications.unsubscribe(sub)
      count
    }
    baseline = queries.call { get administratio_expenses_path }

    8.times do |i|
      ex = @hub.expenses.create!(name: "Pièce #{i}", amount_excl_vat_euros: "10", vat_rate: "6",
                                 status: "processing", payment_type: "bank_transfer",
                                 invoice_date: Date.current, expense_type: "merchandise")
      reconcile(ex, -1_060, "VIREMENT #{i}")
    end
    grown = queries.call { get administratio_expenses_path }
    assert_response :success
    assert_operator grown, :<=, baseline + 2,
                    "8 pièces rapprochées de plus ne doivent pas ajouter de requête par ligne (#{baseline} → #{grown})"
  end

  # ── Fiche de la pièce ────────────────────────────────────────────────────
  test "l'URL directe d'une dépense rend une page pleine avec ses mouvements" do
    reconcile(@expense, -12_100, "VIREMENT DELBARD FACT 2026-114")
    get administratio_expense_path(@expense)
    assert_response :success
    assert_select "[data-testid=expense-detail-page]"
    assert_select "[data-testid=expense-detail-modal]", false
    assert_select "[data-testid=document-transaction]", 1
    assert_select "[data-testid=document-reconcile-badge]", text: I18n.t("administratio.filters.settled")
    assert_match "VIREMENT DELBARD FACT 2026-114", response.body
    # La date en petit calendrier (jour en grand), le compte avec son logo.
    assert_select "[data-testid=document-transaction] [data-testid=calendrier-date]", text: /#{Date.current.day}/
    assert_select "[data-testid=document-transaction] [data-testid=compte-logo][data-logo=initiales][aria-label=?]", "Compte courant"
  end

  test "la requête turbo-frame rend la fiche en modale" do
    get administratio_expense_path(@expense), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    assert_select "turbo-frame#document_modal"
    assert_select "[data-testid=expense-detail-modal]"
    assert_select "[data-testid=expense-detail-page]", false
  end

  test "une pièce soldée en deux fois est marquée partiellement rapprochée" do
    reconcile(@expense, -5_000, "ACOMPTE 1")
    reconcile(@expense, -3_000, "ACOMPTE 2")
    get administratio_expense_path(@expense)
    assert_select "[data-testid=document-transaction]", 2
    assert_select "[data-testid=document-reconcile-badge]", text: I18n.t("administratio.filters.partially_reconciled")
    assert_select "[data-testid=document-reconciled-total]", text: /80,00 €.*121,00 €/
  end

  test "une pièce sans rapprochement affiche l'état vide et pas de badge" do
    get administratio_expense_path(@expense)
    assert_select "[data-testid=document-no-transaction]"
    assert_select "[data-testid=document-reconcile-badge]", false
  end

  # Isolation multi-hubs (ISC-204) : la fiche d'une pièce d'un autre hub est introuvable.
  test "la fiche d'une pièce d'un autre hub renvoie 404" do
    other = hubs(:catalunya)
    foreign = other.expenses.create!(name: "Pièce d'un autre hub", amount_excl_vat_euros: "10",
                                     vat_rate: "6", status: "processing", payment_type: "bank_transfer",
                                     invoice_date: Date.current, expense_type: "merchandise")
    get administratio_expense_path(foreign)
    assert_response :not_found
    assert_no_match(/#{foreign.name}/, response.body)
  end

  # ── Colonne « Taux TVA » ─────────────────────────────────────────────────
  test "la colonne TVA rend le taux unique et les taux distincts croissants d'une pièce multi-taux" do
    @hub.expenses.create!(name: "Facture mixte", amount_excl_vat_euros: "0", vat_rate: "21",
                          status: "processing", payment_type: "bank_transfer", invoice_date: Date.current,
                          expense_type: "services_and_goods",
                          lines_attributes: [
                            { label: "Services", amount_euros: "100", vat_rate: "21" },
                            { label: "Biens", amount_euros: "50", vat_rate: "6" },
                            { label: "Transport", amount_euros: "10", vat_rate: "12" }
                          ])
    get administratio_expenses_path
    assert_select "[data-testid=expense-vat-cell]", text: /21 %/
    assert_select "[data-testid=expense-vat-cell]", text: /6 \+ 12 \+ 21 %/
    assert_select "[data-testid=expense-vat-multi]", text: I18n.t("administratio.filters.vat_multi")
  end

  # ── Filtre par pôle (dépenses) ───────────────────────────────────────────
  test "le filtre par pôle porte sur TOUS les pôles de la dépense et recalcule les totaux" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
    @expense.update!(pole_ids: [ academy.id, nursery.id ])
    only_nursery = @hub.expenses.create!(name: "Facture pépinière seule", amount_excl_vat_euros: "40",
                                         vat_rate: "6", status: "processing", payment_type: "bank_transfer",
                                         invoice_date: Date.current, expense_type: "merchandise",
                                         pole_ids: [ nursery.id ])

    get administratio_expenses_path(pole_id: academy.id)
    assert_response :success
    assert_match @expense.name, response.body          # sort sur son 1er pôle…
    assert_no_match(/#{only_nursery.name}/, response.body)
    assert_equal 12_100, assigns_total_ttc             # totaux recalculés sur le filtre

    get administratio_expenses_path(pole_id: nursery.id)
    assert_match @expense.name, response.body          # …et sur son 2e (source multi-pôles)
    assert_match only_nursery.name, response.body
    assert_equal 12_100 + 4_240, assigns_total_ttc
  end

  test "le filtre par pôle se combine avec la recherche, le statut et le trimestre" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    @expense.update!(pole_ids: [ academy.id ])
    other = @hub.expenses.create!(name: "Autre pièce Academy", amount_excl_vat_euros: "40", vat_rate: "6",
                                  status: "paid", payment_type: "bank_transfer", invoice_date: Date.current,
                                  expense_type: "merchandise", pole_ids: [ academy.id ])

    get administratio_expenses_path(pole_id: academy.id, q: "Terreau", status: "processing")
    assert_match @expense.name, response.body
    assert_no_match(/#{other.name}/, response.body)
    # Les pastilles de statut et la pagination conservent le pôle et la recherche.
    assert_select "[data-testid=status-filter] a[href*='pole_id=#{academy.id}']"
    assert_select "[data-testid=status-filter] a[href*='q=Terreau']"
  end

  # ── Miroir recettes ──────────────────────────────────────────────────────
  test "la recette porte la même icône, la même fiche et la colonne TVA" do
    revenue = @hub.revenues.create!(name: "Formation Sol Vivant", amount_excl_vat_euros: "200",
                                    vat_rate: "0", status: "confirmed", payment_method: "bank_transfer",
                                    date: Date.current)
    reconcile(revenue, 20_000, "PAIEMENT INSCRIPTION SOL VIVANT")

    get administratio_revenues_path
    assert_response :success
    assert_select "[data-testid=revenue-reconciled-yes]"
    assert_select "[data-testid=revenue-vat-cell]", text: /0 %/

    get administratio_revenue_path(revenue)
    assert_response :success
    assert_select "[data-testid=revenue-detail-page]"
    assert_select "[data-testid=document-transaction]", 1
    assert_select "[data-testid=document-reconcile-badge]", text: I18n.t("administratio.filters.settled")
    assert_match "PAIEMENT INSCRIPTION SOL VIVANT", response.body

    get administratio_revenue_path(revenue), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "turbo-frame#document_modal"
    assert_select "[data-testid=revenue-detail-modal]"
  end

  test "la dépense rapprochée affiche le logo de la banque de son mouvement" do
    triodos = CashAccount.create!(hub: @hub, name: "Triodos", kind: "bank")
    triodos.transactions.create!(amount_cents: -12_100, date: Date.current, source: "manual", memo: "DELBARD", currency: "EUR")
           .reconcile_with!(@expense)

    get administratio_expenses_path
    assert_response :success
    assert_select "[data-testid=expense-reconciled-source] [data-logo=triodos]"
    assert_select "[data-testid=expense-reconciled-yes][title=?]", "Rapprochée d'un mouvement Triodos"
  end

  # 2026-11-01 (Michael) : une recette rapprochée montre le logo de la source
  # (Stripe, banque) au lieu de l'icône lien ; l'infobulle la nomme.
  test "la recette rapprochée affiche le logo Stripe ou banque de son mouvement" do
    stripe = CashAccount.create!(hub: @hub, name: "Stripe", kind: "bank")
    triodos = CashAccount.create!(hub: @hub, name: "Triodos", kind: "bank")
    par_stripe = @hub.revenues.create!(name: "Inscription Stripe", amount_excl_vat_euros: "50",
                                       vat_rate: "0", status: "received", date: Date.current)
    par_banque = @hub.revenues.create!(name: "Virement commune", amount_excl_vat_euros: "300",
                                       vat_rate: "0", status: "received", date: Date.current)
    sans = @hub.revenues.create!(name: "Pas encore payée", amount_excl_vat_euros: "80",
                                 vat_rate: "0", status: "confirmed", date: Date.current)
    stripe.transactions.create!(amount_cents: 5_000, date: Date.current, source: "manual", memo: "ch_1", currency: "EUR")
          .reconcile_with!(par_stripe)
    triodos.transactions.create!(amount_cents: 30_000, date: Date.current, source: "manual", memo: "VIR", currency: "EUR")
           .reconcile_with!(par_banque)

    get administratio_revenues_path
    assert_response :success
    assert_select "##{ActionView::RecordIdentifier.dom_id(par_stripe, :rangee)}" do
      assert_select "[data-testid=revenue-reconciled-source] [data-logo=stripe]"
      assert_select "[data-testid=revenue-reconciled-yes][title=?]", "Rapprochée d'un mouvement Stripe"
    end
    assert_select "##{ActionView::RecordIdentifier.dom_id(par_banque, :rangee)}" do
      assert_select "[data-testid=revenue-reconciled-source] [data-logo=triodos]"
      assert_select "[data-testid=revenue-reconciled-yes][title=?]", "Rapprochée d'un mouvement Triodos"
    end
    assert_select "##{ActionView::RecordIdentifier.dom_id(sans, :rangee)}" do
      assert_select "[data-testid=revenue-reconciled-source]", false
      assert_select "[data-testid=revenue-reconciled-no]"
    end
  end

  # PR 4 — la fiche s'ouvre en panneau latéral ; le justificatif y est rendu dans
  # la fiche, ou une invitation à en ajouter un. La page pleine le met à gauche.
  test "la fiche d'une pièce justifiée affiche le document dans le panneau" do
    get administratio_expense_path(@expense), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "dialog.tn-drawer[data-testid=expense-detail-modal]"
    assert_select "[data-testid=expense-detail-document]", false
    assert_select "[data-testid=fiche-sans-justificatif]"

    @expense.documents.attach(io: file_fixture("document.pdf").open, filename: "facture.pdf", content_type: "application/pdf")
    @expense.documents.attach(io: StringIO.new("x"), filename: "notes.txt", content_type: "text/plain")
    get administratio_expense_path(@expense), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "dialog.tn-drawer[data-testid=expense-detail-modal]" do
      assert_select "[data-testid=expense-detail-document] iframe[data-testid=document-viewer-pdf][title=?]", "facture.pdf"
      assert_select "[data-testid=document-viewer-tab]", 2
      assert_select "[data-testid=document-viewer-piece][hidden]", 1 # la 2e pièce attend son onglet
      assert_select "[data-testid=expense-detail-name]", text: "Terreau bio 40L"
    end

    get administratio_expense_path(@expense)
    assert_select "[data-testid=expense-detail-document]"
    assert_select "[data-testid=expense-detail-page]"
    assert_select "dialog.tn-drawer", false
  end

  test "?piece= rouvre le panneau sur la liste, jamais pour une pièce d'un autre hub" do
    get administratio_expenses_path(piece: @expense.id)
    assert_select "turbo-frame#document_modal[src=?]", administratio_expense_path(@expense)
    autre = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "paid")
    get administratio_expenses_path(piece: autre.id)
    assert_select "turbo-frame#document_modal"
    assert_select "turbo-frame#document_modal[src]", false
  end

  private

  # Le total TTC du pied de tableau (les totaux portent sur TOUT le filtre).
  def assigns_total_ttc
    css_select("tfoot [data-testid=expenses-footer-total_incl_vat]").first.text
      .gsub(/[^\d,]/, "").tr(",", ".").to_f.*(100).round
  end
end
