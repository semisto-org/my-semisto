require "test_helper"

# #1017 (ISC-854 / ISC-855) — LE BILAN D'UNE FORMATION, lisible depuis l'outil
# par ses membres, SANS grant `academio` ni `administratio`.
#
# Ce que ces tests tiennent, dans l'ordre d'importance :
#
#   1. UNE SEULE VÉRITÉ. Le rapport par activité et la ligne de la lentille
#      disent le MÊME chiffre, activité par activité — vérifié sur une dépense
#      ventilée sur DEUX projets, le cas exact où deux implémentations
#      divergeraient (l'une prendrait le total de la pièce, l'autre sa part).
#      Et les tableaux de la page retombent sur ses propres chiffres de tête :
#      un en-tête qui ne serait pas la somme de ce qu'il coiffe est un mensonge
#      d'écran, pas seulement un défaut de calcul.
#   2. LE BILAN LIT, L'ADMINISTRATIF AGIT. Aucune saisie ici ; le lien vers
#      l'Administratif n'apparaît qu'avec le grant — jamais de lien mort.
#   3. L'ACCÈS EST CELUI DE LA SPINE. Membre du projet → 200 ; non-membre d'un
#      `invite_only`, hub B, projet non-academy → 404.
class TrainingFinancesWebTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    # `two` est membre SIMPLE du hub et ne porte AUCUN grant : c'est le
    # coordinateur de formation de la règle Michael du 2026-09-01.
    @user = users(:two)
    sign_in_as @user
    post switch_hub_path(@hub)

    @type = @hub.training_types.create!(name: "Cursus")
    @activity = Project.create!(hub: @hub, name: "Forêt-jardin 2026", kind: "academy",
                                academy_status: "confirmed", registration_mode: "closed",
                                creator: @user, access: "invite_only", training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    # Une SECONDE formation : elle partage une dépense avec la première, et c'est
    # tout l'intérêt du jeu de données.
    @autre = Project.create!(hub: @hub, name: "Taille douce 2026", kind: "academy",
                             academy_status: "confirmed", registration_mode: "closed",
                             creator: @user, access: "all_access", training_type: @type)
    @autre.project_memberships.create!(user: @user)

    @tarif = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 30_000),
      title: "Plein tarif").recordable

    @soldee   = inscrire!("Ada", "ada@example.com", paid_cents: 30_000)
    @partiel  = inscrire!("Bruno", "bruno@example.com", paid_cents: 10_000)
    @impayee  = inscrire!("Chloé", "chloe@example.com", paid_cents: 0, pending_cents: 5_000)

    # Une AUTRE RECETTE rattachée à la formation (subside).
    @hub.revenues.create!(name: "Subside régional", amount_excl_vat_euros: "500", vat_rate: "0",
                          payment_method: "bank_transfer", status: "received",
                          received_at: Date.new(2026, 8, 12), project: @activity)

    # LA DÉPENSE VENTILÉE SUR DEUX PROJETS — 600 € HT, dont 200 pour cette
    # formation et 400 pour l'autre. Le cas qui départage les implémentations.
    @depense = @hub.expenses.create!(
      name: "Location de la salle", amount_excl_vat_euros: "600", vat_rate: "0",
      payment_type: "bank_transfer", status: "paid", invoice_date: Date.new(2026, 8, 20),
      category: "Logistique",
      allocations_attributes: [ { project_id: @activity.id, amount_euros: "200" },
                                { project_id: @autre.id,    amount_euros: "400" } ])
  end

  # ── 1. UNE SEULE VÉRITÉ ─────────────────────────────────────────────────────

  test "le rapport par activité dit exactement ce que dit la ligne de la lentille" do
    lentille = Academio::FinancialReport.new(@hub)

    [ @activity, @autre ].each do |activity|
      ligne   = lentille.rows.find { |r| r[:activity] == activity }
      rapport = Academio::ActivityFinancialReport.for(activity)
      assert_not_nil ligne, "la lentille ne liste pas #{activity.name}"

      assert_equal ligne[:inscriptions_cents],  rapport.inscriptions_cents,  "encaissé — #{activity.name}"
      assert_equal ligne[:pending_cents],       rapport.pending_cents,       "en attente — #{activity.name}"
      assert_equal ligne[:other_revenue_cents], rapport.other_revenue_cents, "autres recettes — #{activity.name}"
      assert_equal ligne[:expenses_cents],      rapport.expenses_cents,      "dépenses — #{activity.name}"
      assert_equal ligne[:net_cents],           rapport.net_cents,           "solde net — #{activity.name}"

      du = lentille.outstanding_rows.find { |r| r[:activity] == activity }
      assert_equal du ? du[:outstanding_cents] : 0, rapport.outstanding_cents, "reste à encaisser — #{activity.name}"
      assert_equal du ? du[:expected_cents] : rapport.expected_cents, rapport.expected_cents, "attendu — #{activity.name}"
    end
  end

  test "une dépense ventilée ne pèse sur chaque formation que SA part" do
    assert_equal 20_000, Academio::ActivityFinancialReport.for(@activity).expenses_cents
    assert_equal 40_000, Academio::ActivityFinancialReport.for(@autre).expenses_cents
    # Le total de la pièce reste 600 € : la part n'est pas une remise.
    assert_equal 60_000, @depense.amount_excl_vat_cents
  end

  test "les chiffres de tête sont la somme des tableaux qu'ils coiffent" do
    r = Academio::ActivityFinancialReport.for(@activity)
    assert_equal r.inscriptions_cents, r.registration_rows.sum { |row| row[:paid_cents] }
    assert_equal r.expected_cents,     r.registration_rows.sum { |row| row[:expected_cents] }
    assert_equal r.other_revenue_cents, r.revenue_rows.sum(&:amount_incl_vat_cents) # lignes = ventilations
    assert_equal r.expenses_cents,      r.expense_rows.sum(&:amount_cents)
    assert_equal 40_000, r.inscriptions_cents          # 300 + 100
    assert_equal 50_000, r.other_revenue_cents         # subside 500 € (TTC, TVA 0)
    assert_equal 20_000, r.expenses_cents              # la part de la salle
    assert_equal 70_000, r.net_cents                   # 400 + 500 − 200
    assert_equal 90_000, r.expected_cents              # 3 × 300 €
    assert_equal 50_000, r.outstanding_cents           # 900 − 400
  end

  # ── 2. LA PAGE ──────────────────────────────────────────────────────────────

  test "un membre du projet SANS grant lit le bilan de sa formation" do
    assert_not @user.granted?("academio", hub: @hub), "le test perd son sens avec le grant academio"
    assert_not @user.granted?("administratio", hub: @hub), "…ou avec le grant administratio"

    get participant_list_finances_path(@list)
    assert_response :success
    assert_select "h1", text: I18n.t("training.finances.title")
    # 2026-10-28 — pas de fil qui remonte au projet : on reste dans Academy.
    assert_select "[data-testid=perma-crumbs]", count: 0
    # Les quatre chiffres de tête.
    assert_select "[data-testid=finances-collected]", text: /400/
    assert_select "[data-testid=finances-other-revenue]", text: /500/
    assert_select "[data-testid=finances-expenses-total]", text: /200/
    assert_select "[data-testid=finances-net]", text: /700/
    # Puis l'attendu et le reste à encaisser.
    assert_select "[data-testid=finances-expected]", text: /900/
    assert_select "[data-testid=finances-outstanding]", text: /500/
    # Et les trois tableaux.
    assert_select "[data-testid=finances-registrations]"
    assert_select "[data-testid=finance-registration-row]", 3
    assert_select "[data-testid=finances-revenues]"
    assert_select "[data-testid=finance-revenue-row]", 1
    assert_select "[data-testid=finances-expenses]"
    assert_select "[data-testid=finance-expense-row]", 1
  end

  test "les impayés sont EN TÊTE du tableau des inscriptions" do
    get participant_list_finances_path(@list)
    noms = css_select("[data-testid=finance-registration-row] td:first-child a").map(&:text).map(&:strip)
    assert_equal [ "Chloé MARTIN", "Bruno MARTIN", "Ada MARTIN" ], noms, # #1176 (ISC-1104)
      "l'ordre suit le RESTE dû décroissant (300, 200, 0) — pas l'ordre d'inscription"
  end

  test "une dépense partagée annonce le total de sa pièce" do
    get participant_list_finances_path(@list)
    assert_select "[data-testid=expense-share-note]", text: /600/
  end

  test "une dépense affectée à une seule formation n'annonce aucune part" do
    @depense.deletion_reason = "Remplacée" # pièce numérotée (audit 2026-10-20)
    @depense.destroy!
    @hub.expenses.create!(name: "Repas", amount_excl_vat_euros: "80", vat_rate: "0",
                          payment_type: "cash", status: "paid", project: @activity)

    get participant_list_finances_path(@list)
    assert_select "[data-testid=finance-expense-row]", 1
    assert_select "[data-testid=expense-share-note]", 0
  end

  # ── 3. LE BILAN LIT, L'ADMINISTRATIF AGIT (ISC-855) ─────────────────────────

  test "sans mouvement ni reste dû : une phrase, jamais des tableaux de zéros" do
    vide = formation_vide!

    get participant_list_finances_path(vide)
    assert_response :success
    assert_select "[data-testid=empty-state]", text: /#{Regexp.escape(I18n.t('training.finances.empty_heading'))}/
    assert_select "[data-testid=training-finances-summary]", 0, "aucun 0,00 € aligné en tête"
    assert_select "[data-testid=finances-registrations]", 0
    assert_select "[data-testid=finances-revenues]", 0
    assert_select "[data-testid=finances-expenses]", 0
    assert_not_includes response.body, "0,00 &euro;"
  end

  test "le lien de saisie n'existe qu'avec le grant administratio — et aucun 403 sans lui" do
    get participant_list_finances_path(@list)
    assert_response :success
    assert_select "a[href=?]", new_administratio_expense_path, 0

    InterfaceGrant.create!(user: @user, hub: @hub, interface: "administratio", granted_by: @user)
    get participant_list_finances_path(@list)
    assert_select "a[href=?]", new_administratio_expense_path, text: I18n.t("training.finances.record_expense")
  end

  test "l'état vide n'offre la sortie qu'à qui peut la prendre" do
    vide = formation_vide!

    get participant_list_finances_path(vide)
    assert_select "[data-testid=empty-action]", 0

    InterfaceGrant.create!(user: @user, hub: @hub, interface: "administratio", granted_by: @user)
    get participant_list_finances_path(vide)
    assert_select "[data-testid=empty-action]", text: I18n.t("training.finances.record_expense")
  end

  test "la sous-page n'offre AUCUNE saisie financière" do
    get participant_list_finances_path(@list)
    # `[data-panel]` = le panneau de contenu du shell ; les formulaires du shell
    # lui-même (recherche, déconnexion) vivent dehors et ne sont pas le sujet.
    assert_select "[data-panel] form", 0, "l'outil lit ; l'Administratif garde les gestes"
    assert_select "[data-panel] input[type=number]", 0
    assert_select "[data-panel] input[name*=amount]", 0
  end

  # ── 4. LA PORTE SUR LA PAGE DE L'OUTIL (ISC-855) ────────────────────────────

  test "la porte « Bilan » de l'outil porte le solde net" do
    get participant_list_path(@list)
    assert_response :success
    assert_select "[data-testid=open-finances][href=?]", participant_list_finances_path(@list)
    assert_select "[data-testid=finances-door-net]", text: /700/
  end

  test "un solde négatif se teinte en danger, un solde positif en succès" do
    get participant_list_path(@list)
    assert_select "[data-testid=finances-door-net].text-feuille-600"

    @hub.expenses.create!(name: "Intervenant", amount_excl_vat_euros: "2000", vat_rate: "0",
                          payment_type: "bank_transfer", status: "paid", project: @activity)
    get participant_list_path(@list)
    assert_select "[data-testid=finances-door-net].text-danger-600"
  end

  # ── 5. L'ACCÈS ──────────────────────────────────────────────────────────────

  # « Fermer Academy » (décision Michael du 2026-10-05) : une session Academy
  # n'est plus lisible par le reste du hub — exception à #1170. Le non-invité
  # tombe en 404, en lecture comme en écriture.
  test "un non-membre d'un projet invite_only ne le lit pas" do
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    fermee = Project.create!(hub: @hub, name: "Formation fermée", kind: "academy",
                             creator: users(:one), access: "invite_only")
    fermee.project_memberships.create!(user: users(:one))
    liste = fermee.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording

    sign_in_as @user # membre du hub, PAS de ce projet
    post switch_hub_path(@hub)
    get participant_list_finances_path(liste)
    assert_response :not_found
    assert_not fermee.writable_by?(@user)
  end

  test "une formation d'un autre hub tombe en 404" do
    autre_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @user, hub: autre_hub) { |m| m.role = "member" }
    projet = Project.create!(hub: autre_hub, name: "Formació", kind: "academy", creator: @user, access: "all_access")
    liste = projet.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    # Session restée sur Wallonie : l'id catalan ne résout pas.
    get participant_list_finances_path(liste)
    assert_response :not_found
  end

  test "un projet NON-academy n'a pas de bilan de formation" do
    cercle = Project.create!(hub: @hub, name: "Cercle des jardiniers", kind: "circle",
                             creator: @user, access: "all_access")
    cercle.project_memberships.create!(user: @user)
    liste = cercle.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    get participant_list_finances_path(liste)
    assert_response :not_found
    # …et sa page d'outil ne porte pas la porte non plus.
    get participant_list_path(liste)
    assert_response :success
    assert_select "[data-testid=open-finances]", 0
  end

  private

  def inscrire!(prenom, email, paid_cents:, pending_cents: 0)
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Martin", email: email)
    rec = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, status: "confirmed", source: "manual",
                                  participant_category: @tarif),
      title: contact.display_name)
    pa = rec.recordable
    pa.payments.create!(amount_cents: paid_cents, status: "paid", kind: "full",
                        paid_at: Time.zone.local(2026, 8, 25, 10)) if paid_cents.positive?
    pa.payments.create!(amount_cents: pending_cents, status: "pending", kind: "balance") if pending_cents.positive?
    rec
  end

  # Une formation SANS le moindre mouvement : ni inscription payante, ni recette,
  # ni dépense. C'est le jeu de données de l'état vide.
  def formation_vide!
    projet = Project.create!(hub: @hub, name: "Atelier greffe", kind: "academy",
                             academy_status: "planned", registration_mode: "closed",
                             creator: @user, access: "all_access")
    projet.project_memberships.create!(user: @user)
    projet.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
  end
end
