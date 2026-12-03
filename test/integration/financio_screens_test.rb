require "test_helper"

# Phase 16 — CHAQUE écran de la lentille Finances rend, pour chaque choix de
# structure, sur un décor qui a quelque chose à dire. Puis les promesses qui
# se lisent à l'écran : la lecture seule, les noms, la projection, la dépense
# prévue, le Reporting d'un projet de design.
class FinancioScreensTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  SCREENS = %i[financio_root_path financio_treasury_path financio_ledger_path financio_pieces_path financio_poles_path
               financio_mileage_path financio_semos_path financio_decide_path financio_unit_costs_path financio_method_path].freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    @world = build_financio_world!(@hub, users(:one))
    financio_grant!(@user)
    conceptio_grant!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "chaque écran rend, pour chaque structure et pour toutes" do
    [ nil, @world[:structure].id, structures(:yggdrasil).id, "all" ].each do |structure_id|
      SCREENS.each do |screen|
        get public_send(screen, structure_id: structure_id)
        assert_response :success, "#{screen} (structure #{structure_id.inspect}) : #{response.status}"
        assert_select "[data-testid=financio-nav]"
      end
    end
  end

  test "En bref : la phrase d'état, les quatre chiffres, la courbe" do
    get financio_root_path
    assert_select "[data-testid=financio-verdict]"
    assert_select "[data-testid=kpi-available]", text: /\d/
    assert_select "[data-testid=kpi-autonomy]"
    assert_select "[data-testid=kpi-result]"
    assert_select "[data-testid=kpi-outstanding]", text: /1[[:space:]]000[[:space:]]€/ # la conférence confirmée, pas encore encaissée
    assert_select "[data-testid=financio-treasury-chart] svg path"
  end

  test "Trésorerie : la projection compte la dépense prévue, et la facture en retard est signalée" do
    get financio_treasury_path
    assert_select "[data-testid=financio-projection]", text: /1[[:space:]]200[[:space:]]€/
    assert_select "[data-testid=financio-receivables]", text: /jours de retard/
    assert_select "[data-testid=financio-planned]", text: /Stand au salon/
  end

  test "Recettes et dépenses : « pour 100 € », catégories, et « Non classé » dit tel quel" do
    get financio_ledger_path
    assert_select "[data-testid=financio-hundred]"
    assert_select "[data-testid=financio-lines-revenues]", text: /Non classé/
    assert_select "[data-testid=financio-team]"
  end

  test "Pièces : en lecture, sans lien d'édition vers Administratif" do
    get financio_pieces_path(kind: "expenses")
    assert_select "[data-testid=financio-piece]", minimum: 3
    assert_select "a[href*='/administratio/']", count: 0
    assert_select "[data-testid=financio-pieces]", text: /Manquant/
  end

  test "Pôles : la cascade et une carte par pôle actif" do
    get financio_poles_path
    assert_select "[data-testid=financio-step]", minimum: 3
    assert_select "[data-testid=financio-pole-card]", minimum: 2
  end

  # Vu en prod le 28/09 : la Pépinière-école, dont les ventes ne créent pas de
  # recette, affichait « Recettes 0 € » et une contribution négative.
  test "Pôles : un pôle sans aucune recette rattachée dit « — », jamais une perte" do
    nursery = financio_pole!(@hub, "nursery", "Pépinière-école")
    pots = @hub.expenses.create!(name: "Pots", amount_excl_vat_cents: 21_800, vat_rate: "0", status: "paid",
                                 invoice_date: Date.current - 3, structure: @world[:structure])
    pots.pole_ids = [ nursery.id ]
    get financio_poles_path
    assert_select "[data-testid=financio-pole-card][data-unlinked=true]", count: 1 do |cards|
      assert_match "Pépinière-école", cards.first.text
      assert_select cards.first, "[data-testid=financio-pole-unlinked]"
      assert_no_match(/−[[:space:]]?218/, cards.first.text)
    end
    assert_select "[data-testid=financio-pole-card][data-unlinked=false]", minimum: 2
  end

  test "Design Lab : le projet, son devis, ce qu'il rapporte par heure" do
    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-row]", text: /Chapelle/
    assert_select "[data-testid=financio-dl-row]", text: %r{/h}
  end

  # 2026-10-23 (Michael) — les projets qui ont des recettes sont l'analyse ; ceux
  # qui n'en ont pas (arrêtés à l'offre, la plupart) viennent à part, avec leur temps.
  test "Design Lab : les projets sans recette sont à part, avec le temps passé jusqu'à l'offre" do
    offre = Project.create!(hub: @hub, name: "Verger de Godinne", kind: "design", creator: @user, access: "all_access",
                            pole: @world[:design], design_phase: "offer")
    financio_timesheet!(offre, user: @user, hours: 6, on: Date.current - 4, phase: "Offre")
    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-projects] [data-testid=financio-dl-row]", count: 1, text: /Chapelle/
    assert_select "[data-testid=financio-dl-projects]", text: /Verger de Godinne/, count: 0
    assert_select "[data-testid=financio-dl-without-revenue]" do
      assert_select "[data-testid=financio-dl-other-row]", count: 1, text: /Verger de Godinne.*6/m
      assert_select "[data-testid=financio-dl-without-revenue-total]", text: /1 projet/
    end
    # Les chiffres du haut ne comptent que les projets réalisés ou en cours.
    assert_select "[data-testid=financio-dl-hours]", text: /13/
  end

  test "Design Lab : sans projet sans recette, la section secondaire ne s'affiche pas" do
    get conceptio_reporting_path
    assert_select "[data-testid=financio-dl-without-revenue]", count: 0
  end

  test "Déplacements : les km de la personne qui conduit, sans aucun nom dans les voitures multiples" do
    get financio_mileage_path
    assert_select "[data-testid=financio-km-total]", text: /120[[:space:]]km/
    assert_select "[data-testid=financio-km-drivers]"
  end

  test "Semos : fermés, l'écran le dit ; ouverts, les totaux sans aucun solde individuel" do
    get financio_semos_path
    assert_select "[data-testid=financio-semos-not-open]"

    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.current.beginning_of_month))
    Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION)
    get financio_semos_path
    assert_select "[data-testid=financio-semos-circulation]", text: /5 Semos/
    assert_select "[data-testid=financio-semos-pot]", text: /0 Semos/
    assert_select "[data-testid=financio-semos-chain]", text: /chaîne d'empreintes intacte/
    assert_select "[data-testid=financio-semos-month]", 1
    assert_no_match members(:one_member).name.to_s, response.body if members(:one_member).name.present?
  end

  test "Semos : l'historique reconnu se lit en totaux, portefeuille ouvert ou non" do
    # L'ouverture tombe AVANT tout le décor de `build_financio_world!` (pointé
    # jusqu'à J-10), jamais au 1er du mois courant : les dix premiers jours du
    # mois, ses 3 h « Semos » de J-9 tombaient sinon dans l'historique (123 h).
    ouverture = (Date.current - 10).beginning_of_month
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: ouverture))
    Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION)
    project = Project.create!(hub: @hub, name: "Jardin", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    Current.set(user: nil, session: nil) do # le décor, pas un geste du lecteur connecté
      { users(:one) => 90, users(:two) => 30 }.each do |user, hours|
        Recording.compose!(bucket: project, creator: users(:one), parent: nil, title: "temps",
                           recordable: Timesheet.new(user: user, hours: hours, billable: false, worked_on: ouverture - 40))
      end
    end
    get financio_semos_path
    assert_select "[data-testid=financio-semos-history]", text: /120 h/
    assert_select "[data-testid=financio-semos-history]", text: /2 personnes, 1 avec portefeuille/
    assert_select "[data-testid=financio-semos-history-granted]", text: "0 Semos"
  end

  test "Décider : les signaux sont calculés" do
    get financio_decide_path
    assert_select "[data-testid=financio-signal-late_receivables]"
  end

  test "Coûts et budget : l'export CSV du projet de budget" do
    get financio_budget_path(format: :csv)
    assert_response :success
    assert_equal "text/csv; charset=utf-8", response.media_type + "; charset=utf-8"
    assert_includes response.body, "Pôle;Type;Catégorie"
  end

  test "Méthode : les dates sont lues en base" do
    get financio_method_path
    assert_select "[data-testid=financio-source-bank]", text: /#{I18n.l(Date.current - 1, format: :long)}/
  end

  # ISC-1552 — recettes 5 000 + 1 000 + 9 200 ; dépenses 1 500 + 600 + 1 850,
  # la dépense prévue (1 200) sortie à sa marche.
  test "Méthode : le pont avec Administratif retombe sur les chiffres de la lentille" do
    get financio_method_path
    assert_select "[data-testid=financio-bridge-unrealized] [role=cell]", text: /1[[:space:]]200[[:space:]]€/
    assert_select "[data-testid=financio-bridge-lens] [role=cell]", text: /15[[:space:]]200[[:space:]]€/
    assert_select "[data-testid=financio-bridge-lens] [role=cell]", text: /3[[:space:]]950[[:space:]]€/
  end

  test "Reporting d'un projet de design : l'argent et le temps" do
    get project_reporting_path(@world[:project])
    assert_response :success
    assert_select "[data-testid=reporting-design-money]"
    assert_select "[data-testid=reporting-design-quote]", text: /18[[:space:]]400[[:space:]]€/
    assert_select "[data-testid=reporting-design-received]", text: /9[[:space:]]200[[:space:]]€/
    assert_select "[data-testid=reporting-design-margin]", text: /16[[:space:]]550[[:space:]]€/ # 18 400 − 1 850
    assert_select "[data-testid=reporting-design-time]", text: /13[[:space:]]h/
    assert_select "[data-testid=reporting-design-by_person]"
    # La section du design remplace les tuiles de compta : pas de « 0,00 € »
    # de recettes qui se lirait comme un fait à côté de « non rattachées ».
    assert_select "[data-testid=reporting-revenues]", count: 0
  end

  # La contribution ASBL (#388) se lit sous le facturé : le montant saisi sur la
  # recette, au prorata de la part ventilée sur le projet, et le taux qui en
  # découle. Sans contribution saisie, l'écran le dit au lieu d'afficher 0 €.
  test "Reporting d'un projet de design : la contribution à l'ASBL sous le facturé" do
    get project_reporting_path(@world[:project])
    assert_select "[data-testid=reporting-design-brought]", text: /Aucune contribution/
    assert_select "[data-testid=reporting-design-contribution]", count: 0

    acompte = @hub.revenues.find_by!(name: "Acompte Chapelle")
    acompte.update!(contribution_cents: 120_000) # 15 % de 8 000 € de prestations
    get project_reporting_path(@world[:project])
    assert_select "[data-testid=reporting-design-contribution]", text: /8[[:space:]]000[[:space:]]€ de prestations.*1[[:space:]]200[[:space:]]€.*15[[:space:]]%/
    assert_select "[data-testid=reporting-design-brought]", text: /1[[:space:]]200[[:space:]]€/

    # Une recette partagée entre deux chantiers ne cède ici que sa part.
    autre = Project.create!(hub: @hub, name: "Voisin", kind: "design", creator: users(:one), access: "all_access")
    acompte.allocations.first.update!(amount_cents: 690_000)
    acompte.allocations.create!(project: autre, amount_cents: 230_000)
    assert_equal 90_000, Financio::ProjectReport.new(@world[:project]).contribution_cents
  end

  # 2026-10-24, Michael (Bois-Joli-Est) : l'offre de 5 000 € inclut 15 % de
  # contribution calculés sur les prestations ; seules les prestations
  # (4 348 €) sont ventilées sur le projet. La contribution (652 €) vient EN
  # PLUS : le facturé reste 5 000 €, et ce que le projet laisse à l'équipe se
  # calcule sur les seules prestations.
  test "Reporting d'un projet de design : la contribution laissée à côté des prestations vient en plus" do
    projet = Project.create!(hub: @hub, name: "Bois-Joli-Est", kind: "design", creator: users(:one), access: "all_access")
    recette = @hub.revenues.create!(name: "Design des abords", amount_excl_vat_cents: 500_000, contribution_cents: 65_217,
                                    date: Date.current, status: "received")
    recette.allocations.create!(project: projet, amount_cents: 434_783)
    depense = @hub.expenses.create!(name: "Prestations Chris", amount_excl_vat_cents: 452_300, invoice_date: Date.current)
    depense.allocations.create!(project: projet, amount_cents: 452_300)

    report = Financio::ProjectReport.new(projet)
    assert_equal 500_000, report.invoiced_cents
    assert_equal 500_000, report.received_cents
    assert_equal 65_217, report.contribution_cents
    assert_equal 434_783, report.services_cents
    assert_in_delta 15.0, report.contribution_rate, 0.01
    assert_equal(-17_517, report.margin_cents)

    get project_reporting_path(projet)
    assert_select "[data-testid=reporting-design-invoiced]", text: /5[[:space:]]000[[:space:]]€/
    assert_select "[data-testid=reporting-design-contribution]", text: /4[[:space:]]348[[:space:]]€ de prestations.*652[[:space:]]€ de contribution à Semisto.*15[[:space:]]%/
    assert_select "[data-testid=reporting-design-brought]", text: /652[[:space:]]€/
    assert_select "[data-testid=reporting-design-margin]", text: /−175[[:space:]]€|-175[[:space:]]€/
  end

  test "Reporting d'un projet de design sans devis ni recette : aucune barre pleine, aucun zéro" do
    bare = Project.create!(hub: @hub, name: "Sans devis", kind: "design", creator: users(:one), access: "all_access", design_phase: "implementation")
    financio_timesheet!(bare, user: users(:one), hours: 2.5, on: Date.current - 1)
    get project_reporting_path(bare)
    assert_select "[data-testid=reporting-design-quote] [style*='width: 0']"
    assert_select "[data-testid=reporting-design-invoiced]", text: /—/
    assert_select "[data-testid=reporting-total-hours]", text: "2,5"
  end

  test "le taux de référence : absent, aucun repère ; posé, le Reporting compare et valorise le hors forfait" do
    get project_reporting_path(@world[:project])
    assert_select "[data-testid=reporting-design-per-hour]", text: /Aucun taux de référence/
    assert_select "[data-testid=reporting-design-beyond]", text: /pas valorisées/
    Financio::Settings.update!(@hub, "reference_hourly_rate_cents" => 6_500)
    get project_reporting_path(@world[:project])
    assert_select "[data-testid=reporting-design-per-hour]", text: /65[[:space:]]€/
    assert_select "[data-testid=reporting-design-beyond]", text: /130[[:space:]]€/ # 2 h × 65 €
  end

  test "« Poser une question » mène au fil de messages du QG" do
    hq = @hub.hq_project || Project.create!(hub: @hub, name: "QG", kind: "hq", creator: users(:one), access: "all_access")
    board = (hq.tools.find_by(kind: "message_board") || hq.install_tool!(kind: "message_board", creator: users(:one))).root_recording
    get financio_decide_path
    assert_select "[data-testid=financio-decide-ask][href=?]", new_message_board_message_path(board)
    assert_select "[data-testid=financio-ask][href=?]", new_message_board_message_path(board)
  end

  test "Réglages › Finances : un admin règle le seuil et le taux" do
    financio_grant!(users(:one))
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    patch hub_settings_finances_path, params: { financio: { safety_months: "4", reference_hourly_rate_euros: "62,50" } }
    assert_redirected_to hub_settings_finances_path
    assert_equal 4.0, Financio::Settings.safety_months(@hub.reload)
    assert_equal 6_250, Financio::Settings.reference_hourly_rate_cents(@hub)
  end

  test "Réglages › Finances : un taux horaire illisible est refusé en alerte, jamais ramené à 1,00 €" do
    financio_grant!(users(:one))
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    Financio::Settings.update!(@hub, "reference_hourly_rate_cents" => 6_500)
    patch hub_settings_finances_path, params: { financio: { safety_months: "4", reference_hourly_rate_euros: "abc" } }
    assert_redirected_to hub_settings_finances_path
    assert_match "de 1 € à 1 000 €", flash[:alert]
    assert_equal 6_500, Financio::Settings.reference_hourly_rate_cents(@hub.reload)
    assert_equal 3.0, Financio::Settings.safety_months(@hub), "rien n'est écrit à moitié"
  end

  test "Réglages › Finances est réservé aux admins" do
    patch hub_settings_finances_path, params: { financio: { safety_months: "9" } }
    assert_equal 3.0, Financio::Settings.safety_months(@hub.reload)
  end

  test "signaler puis retirer une dépense prévue" do
    assert_difference -> { @hub.expenses.where(status: "planned").count }, +1 do
      post financio_planned_expenses_path, params: { expense: { name: "Brochure", amount_excl_vat_euros: "900", payment_date: Date.current + 20,
                                                                structure_id: @world[:structure].id } }
    end
    expense = @hub.expenses.find_by!(name: "Brochure")
    assert_equal "planned", expense.status
    assert_equal @user, expense.requested_by
    get financio_treasury_path
    assert_select "[data-testid=financio-planned]", text: /Brochure/

    assert_difference -> { @hub.expenses.count }, -1 do
      delete financio_planned_expense_path(expense)
    end
  end

  test "on ne retire pas la dépense prévue d'un autre" do
    other = @world[:planned]
    assert_no_difference -> { @hub.expenses.count } do
      delete financio_planned_expense_path(other)
    end
  end
end
