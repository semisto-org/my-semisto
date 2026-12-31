require "test_helper"

# #749 — le remboursement mensuel des kilomètres. C'est de la comptabilité : ce
# qui est éprouvé ici, avant tout, c'est qu'un kilomètre n'est JAMAIS remboursé
# deux fois, et qu'un lancement raté ne laisse pas des lignes marquées
# « remboursées » sans note en face.
class MileageClaimsGenerationJobTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @hub.update!(timezone: "Europe/Brussels")
    @hub.ensure_default_structure!
    @projet = projet("Chantier")
    @other_project = projet("Verger")
  end

  def projet(name)
    Project.create!(hub: @hub, name: name, kind: "circle", creator: @user, time_tracking_enabled: true)
  end

  def ligne(km:, worked_on: 1.month.ago.to_date, user: @user, project: @projet, hours: 2)
    Recording.compose!(bucket: project, creator: user, parent: nil,
                       recordable: Timesheet.new(user: user, hours: hours, billable: true,
                                                 worked_on: worked_on, kilometers: km),
                       title: "temps").recordable
  end

  def launch(on: Date.current) = MileageClaimsGenerationJob.perform_now(on: on)

  # ── La génération ──────────────────────────────────────────────────────
  test "une note par membre, approuvée, avec le total des km et le tarif du hub" do
    ligne(km: 40)
    ligne(km: 60)
    ligne(km: 10, user: @other_one)

    assert_difference -> { MileageClaim.count }, 2 do
      launch
    end

    note = MileageClaim.find_by(user: @user)
    assert_predicate note, :approved?
    assert_equal 100, note.kilometers
    assert_equal @hub.mileage_rate_cents, note.rate_cents
    assert_equal 100 * @hub.mileage_rate_cents, note.amount_cents
    assert_nil note.decided_by, "décision SYSTÈME : personne ne l'a approuvée"
    assert_equal I18n.t("administratio.mileage_claims.system_decision"), note.decision_reason
    assert_equal 1.month.ago.to_date.strftime("%Y-%m"), note.period
  end

  test "le trajet est détaillé ligne par ligne — c'est la pièce justificative" do
    ligne(km: 40, worked_on: 1.month.ago.to_date.beginning_of_month)
    ligne(km: 60, worked_on: 1.month.ago.to_date.end_of_month, project: @other_project)

    launch
    trip = MileageClaim.find_by(user: @user).journey
    assert_equal 2, trip.lines.size, "une ligne par déplacement — « 100 km » seul ne serait pas contrôlable"
    assert_match "Chantier", trip
    assert_match "Verger", trip
    assert_match "40 km", trip
    assert_match "60 km", trip
  end

  test "les timesheets couverts sont LIÉS à la note" do
    a = ligne(km: 40)
    b = ligne(km: 60)
    launch
    note = MileageClaim.find_by(user: @user)
    assert_equal note.id, a.reload.mileage_claim_id
    assert_equal note.id, b.reload.mileage_claim_id
    assert_equal [ a.id, b.id ].sort, note.timesheets.pluck(:id).sort
  end

  # ── L'idempotence, le cœur du sujet ────────────────────────────────────
  test "relancer le job ne rembourse pas deux fois" do
    ligne(km: 40)
    launch
    assert_equal 1, MileageClaim.count

    assert_no_difference [ -> { MileageClaim.count }, -> { Expense.count } ] do
      launch
      launch
      launch(on: 1.month.from_now.to_date)
    end
  end

  test "un membre sans kilomètre ne produit AUCUNE note vide" do
    ligne(km: 0)
    assert_no_difference -> { MileageClaim.count } do
      launch
    end
  end

  test "les km = 0 ne sont jamais inclus dans une note qui existe par ailleurs" do
    ligne(km: 40)
    zero = ligne(km: 0)
    launch
    assert_equal 40, MileageClaim.find_by(user: @user).kilometers
    assert_nil zero.reload.mileage_claim_id, "une ligne sans km n'est pas « remboursée »"
  end

  test "les SAISIES TARDIVES des mois précédents sont ramassées au passage suivant" do
    old = ligne(km: 25, worked_on: 5.months.ago.to_date)
    recent = ligne(km: 15, worked_on: 1.month.ago.to_date)
    launch
    note = MileageClaim.find_by(user: @user)
    assert_equal 40, note.kilometers, "sinon une saisie tardive ne serait jamais remboursée"
    assert_equal note.id, old.reload.mileage_claim_id
    assert_equal note.id, recent.reload.mileage_claim_id
  end

  test "une ligne du mois EN COURS attend le passage suivant" do
    ligne(km: 30, worked_on: Date.current)
    assert_no_difference -> { MileageClaim.count } do
      launch
    end
  end

  # ── La dépense et ses ventilations ─────────────────────────────────────
  test "la dépense naît PRÊTE AU PAIEMENT, sur la structure par défaut, au nom du membre" do
    ligne(km: 100)
    launch
    note = MileageClaim.find_by(user: @user)
    expense = note.expense

    assert_not_nil expense
    assert_equal "ready_for_payment", expense.status
    assert_nil expense.payment_date, "elle n'est pas encore payée"
    assert_equal MileageClaim::EXPENSE_CATEGORY, expense.category
    assert_equal @user.display_name, expense.supplier
    assert_equal note.amount_cents, expense.amount_excl_vat_cents
    assert_equal @hub.ensure_default_structure!.id, expense.structure_id
  end

  test "la dépense est ventilée par projet au PRO-RATA des km, au centime" do
    ligne(km: 70, project: @projet)
    ligne(km: 30, project: @other_project)
    launch
    expense = MileageClaim.find_by(user: @user).expense

    allocations = expense.allocations.to_a
    assert_equal 2, allocations.size
    assert_equal expense.amount_excl_vat_cents, allocations.sum(&:amount_cents),
      "la somme des ventilations DOIT égaler le total — sinon la dépense ment"
    by_project = allocations.index_by { |a| a.project.name }
    assert_in_delta expense.amount_excl_vat_cents * 0.7, by_project["Chantier"].amount_cents, 1
  end

  test "un pro-rata qui ne tombe pas juste reste exact au centime" do
    ligne(km: 1, project: @projet)
    ligne(km: 1, project: @other_project)
    ligne(km: 1, project: projet("Troisième"))
    launch
    expense = MileageClaim.find_by(user: @user).expense
    assert_equal expense.amount_excl_vat_cents, expense.allocations.sum(:amount_cents)
  end

  # ── Le paiement ────────────────────────────────────────────────────────
  test "marquer payée met à jour la dépense LIÉE, sans en créer une seconde" do
    ligne(km: 40)
    launch
    note = MileageClaim.find_by(user: @user)
    expense = note.expense

    assert_no_difference -> { Expense.count } do
      note.mark_paid!(on: Date.current)
    end
    assert_predicate note.reload, :paid?
    assert_equal expense.id, note.expense_id, "sinon le hub décaisserait deux fois dans sa compta"
    assert_equal "paid", expense.reload.status
    assert_equal Date.current, expense.payment_date
  end

  # ── Le fuseau ──────────────────────────────────────────────────────────
  test "les bornes se calculent dans le fuseau du HUB, pas en UTC" do
    # Le conteneur de prod tourne en UTC : le 1er du mois à 00 h 30 UTC, il est
    # déjà 2 h 30 à Bruxelles — le même jour, mais la règle doit être écrite.
    @hub.update!(timezone: "Europe/Brussels")
    ligne(km: 20, worked_on: 1.month.ago.to_date.end_of_month)
    launch(on: Date.current.beginning_of_month)
    assert_equal 20, MileageClaim.find_by(user: @user)&.kilometers
  end

  # ── L'isolation ────────────────────────────────────────────────────────
  test "les hubs ne se mélangent pas" do
    other_hub = hubs(:catalunya)
    other_hub.ensure_default_structure!
    pau = User.create!(email_address: "pau-km@example.cat", password: "password", full_name: "Pau")
    Membership.create!(user: pau, hub: other_hub, role: "member")
    cat_project = Project.create!(hub: other_hub, name: "Cat", kind: "circle", creator: pau, time_tracking_enabled: true)
    Recording.compose!(bucket: cat_project, creator: pau, parent: nil,
                       recordable: Timesheet.new(user: pau, hours: 1, billable: true,
                                                 worked_on: 1.month.ago.to_date, kilometers: 50),
                       title: "temps")
    ligne(km: 10)
    launch

    assert_equal 10, MileageClaim.find_by(hub: @hub, user: @user).kilometers
    assert_equal 50, MileageClaim.find_by(hub: other_hub, user: pau).kilometers
  end

  test "le caractère bénévole n'empêche pas le remboursement du trajet" do
    Recording.compose!(bucket: @projet, creator: @user, parent: nil,
                       recordable: Timesheet.new(user: @user, hours: 3, billable: false,
                                                 worked_on: 1.month.ago.to_date, kilometers: 80),
                       title: "temps")
    launch
    assert_equal 80, MileageClaim.find_by(user: @user).kilometers,
      "rembourser un trajet n'a rien à voir avec la facturation d'un client"
  end
end
