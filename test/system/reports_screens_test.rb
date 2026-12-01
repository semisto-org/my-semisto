require "application_system_test_case"

# ISC-39 / ISC-39b — passe visuelle des écrans de rapports (art. 1161).
#
# Chaque écran est visité avec des données représentatives et capturé. Deux
# raisons de le faire ici plutôt qu'en navigateur piloté à la main : la capture
# est régénérable par n'importe qui, et le jeu de données est explicite — une
# capture d'un écran vide ne prouve rien.
class ReportsScreensTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Camille Dupont")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @other = users(:two)
    @other.update!(full_name: "Michael Brasseur")
    Membership.find_or_create_by!(user: @other, hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    @project.project_memberships.create!(user: @other)
    todoset = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: todoset, recordable: Todolist.new, title: "Plantation")

    seed_work
    seed_finance
    seed_timesheets
  end

  def todo(title:, due_on: nil, assignees: [])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                             recordable: Todo.new(due_on: due_on), title: title)
    assignees.each { |u| rec.recordable.todo_assignments.create!(user: u) }
    rec
  end

  def seed_work
    todo(title: "Commander les porte-greffes", due_on: Date.current + 4, assignees: [ @other ])
    todo(title: "Préparer le paillage", due_on: Date.current + 11, assignees: [ @user ])
    todo(title: "Relancer la pépinière", due_on: Date.current - 2, assignees: [ @user ])
    todo(title: "Devis clôture", due_on: Date.current - 12)
    todo(title: "Photographier les parcelles")
  end

  def seed_finance
    pole = @hub.poles.create!(label: "Design Lab", position: 1)
    autre = @hub.poles.create!(label: "Pépinière", position: 2)
    e = @hub.expenses.create!(name: "Plants et terreau", amount_excl_vat_cents: 128_000, invoice_date: Date.current - 40)
    e.expense_poles.create!(pole: pole)
    e.allocations.create!(project: @project, amount_cents: 128_000)
    partagee = @hub.expenses.create!(name: "Outillage partagé", amount_excl_vat_cents: 64_000, invoice_date: Date.current - 15)
    [ pole, autre ].each { |p| partagee.expense_poles.create!(pole: p) }
    @hub.expenses.create!(name: "Frais divers", amount_excl_vat_cents: 21_000, invoice_date: Date.current - 5)
    @hub.revenues.create!(name: "Formation jardin-forêt", amount_excl_vat_cents: 340_000, date: Date.current - 20, pole: pole, project: @project)
    @hub.revenues.create!(name: "Vente de plants", amount_excl_vat_cents: 96_000, date: Date.current - 3, pole: autre)
  end

  def seed_timesheets
    root = @project.install_tool!(kind: "reporting", name: "Reporting", creator: @user).root_recording
    # #1242 — le jeu porte une ligne HORS FORFAIT : sans elle, la colonne et la
    # tuile qui la rendent seraient capturées à zéro, ce qui ne prouve rien.
    [ [ @user, 6.5, true, false, "Design du verger" ],
      [ @user, 3.0, false, false, "Chantier collectif" ],
      [ @other, 4.25, true, false, "Suivi de chantier" ],
      [ @other, 2.0, true, true, "Reprise hors forfait" ] ].each do |u, hours, billable, au_dela, label|
      Recording.compose!(bucket: @project, creator: u, parent: root,
                         recordable: Timesheet.new(user: u, hours: hours, worked_on: Date.current - 3,
                                                   billable: billable, beyond_package: au_dela), title: label)
    end
  end

  test "every report screen renders with real content" do
    sign_in_as @user
    visit reports_path

    {
      "reports-index" => reports_path,
      "lineup" => lineup_report_path,
      "upcoming" => upcoming_report_path,
      "overdue" => overdue_report_path,
      "unassigned" => unassigned_report_path,
      "assignments" => person_assignments_report_path,
      "activity" => person_activity_report_path,
      "throughput" => throughput_report_path,
      "finance" => finance_report_path,
      "timesheets" => timesheets_report_path
    }.each do |name, path|
      visit path
      # La barre de rapports est le fil conducteur : sa présence prouve que
      # l'écran a rendu, pas seulement répondu 200.
      assert_selector "[data-testid=reports-nav]", wait: ATTENTE_SERVEUR
      assert_no_text "translation missing"
      assert_no_text "<%"
      take_screenshot
      Rails.logger.info("[reports-screens] #{name} capturé")
    end
  end

  test "the finance screen shows its totals and both breakdowns" do
    sign_in_as @user
    visit finance_report_path

    # 340 000 + 96 000 cents = 4 360,00 EUR — l'attendu d'alors divisait par
    # 1 000 (l'echelle a ete corrigee depuis, #696 tri « perime »).
    assert_selector "[data-testid=total-revenues]", text: /4 360,00/
    assert_selector "[data-testid=finance-by-pole] [data-testid=finance-line]", minimum: 2
    assert_selector "[data-testid=finance-by-project] [data-testid=finance-line]", minimum: 1
    assert_selector "[data-testid=unallocated-note]" # les 210 € sans pôle sont annoncés
    take_screenshot
  end

  test "the lineup draws bars with milestones" do
    sign_in_as @user
    visit lineup_report_path

    assert_selector "[data-testid=lineup-row]"
    assert_selector "[data-testid=lineup-milestone]", minimum: 2
    take_screenshot
  end

  test "the timesheets screen splits billable from volunteer" do
    sign_in_as @user
    visit timesheets_report_path

    assert_selector "[data-testid=total-hours]", text: /15,75|15.75/
    assert_selector "[data-testid=billable-hours]", text: /10,75|10.75/
    # ISC-1239 (#1242) — la ligne « Hors forfait » est SÉPARÉE, à côté des
    # facturables : c'est le chiffre qu'on vient chercher, il ne se noie pas.
    assert_selector "[data-testid=beyond-package-hours]", text: /2/
    assert_selector "[data-testid=volunteer-hours]", text: /3/
    # La coupe descend jusqu'à la ligne par projet — savoir QUELS projets
    # dépassent leur forfait est la moitié de l'intérêt du chiffre.
    assert_selector "[data-testid=timesheets-by-project] [data-testid=row-beyond-package]", text: /2/
    # Pleine page et non viewport : à 390 px, la ligne « Hors forfait » et la
    # colonne par projet tombent sous le pli — une capture qui les coupe ne
    # prouve pas ce que ce banc vient de mesurer.
    screenshot_fullpage("1242-rapport-hors-forfait")
  end
end
