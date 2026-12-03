require "test_helper"

# Phase 0b Semos — Legacy::NotionTimesheetsImporter. Lignes SYNTHÉTIQUES imitant le
# dump `Reference/notion-timesheets-dump.json` (mêmes clés). Couvre : création via la
# spine, statut → billable, personne par email, membre inconnu → créateur + marqueur,
# ignore, doublon probable, chaîne legacy (corrections sans doublon, déplacement de
# projet), idempotence, kilomètres jamais repris, description bornée à 140.
class LegacyNotionTimesheetsImporterTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
    @project = @hub.projects.create!(kind: "design", name: "Walhain", creator: @creator)
  end

  def importer = Legacy::NotionTimesheetsImporter.new(hub: @hub, creator: @creator)

  def row(overrides = {})
    {
      notion_id: SecureRandom.hex(16), notion_created_at: "2026-03-02T10:00:00.000Z",
      worked_on: "2026-03-02", hours: 2.5, title: "Visite de terrain", type: "Design", km: nil, km_status: nil,
      notion_remu: "Semos", notion_member: "Two <two@example.com>",
      status: "benevole", member_email: "two@example.com", member_name: "Two",
      project_id: @project.id, project_name: @project.name,
      legacy_table: nil, legacy_id: nil, validated: true
    }.merge(overrides)
  end

  def timesheets_of(project) = Timesheet.joins(:recording).where(recordings: { bucket_id: project.id })

  test "crée une timesheet composée sur le projet choisi, bénévole, datée de Notion" do
    imp = importer
    imp.run([ row ])

    assert_equal 1, imp.report.created
    sheet = timesheets_of(@project).sole
    assert_equal users(:two), sheet.user
    assert_equal Date.new(2026, 3, 2), sheet.worked_on
    assert_equal 2.5, sheet.hours.to_f
    assert_not sheet.billable
    assert_equal "Design", sheet.phase
    assert_equal "Visite de terrain", sheet.description
    assert_equal "#{users(:two).display_name} · 2.5 h", sheet.recording.title
    assert_equal Time.zone.parse("2026-03-02T10:00:00Z"), sheet.created_at
    assert @project.reload.time_tracking_enabled?
    assert_equal sheet, LegacyRef.where(legacy_table: "notion_timesheets").sole.new_record
  end

  test "statut facturé → billable ; kilomètres « À envoyer » repris dans le champ des trajets" do
    imp = importer
    imp.run([ row(status: "facture", km: 92, km_status: "À envoyer") ])

    sheet = timesheets_of(@project).sole
    assert sheet.billable
    assert_equal 92, sheet.kilometers
    assert_equal "Visite de terrain", sheet.description
    assert_empty imp.km_already_reimbursed
  end

  test "kilomètres déjà « Envoyé » ou « Payé » via Notion → 0 dans le champ, notés dans la description, listés" do
    imp = importer
    imp.run([ row(km: 44, km_status: "Envoyé") ])

    sheet = timesheets_of(@project).sole
    assert_equal 0, sheet.kilometers
    assert_equal "Visite de terrain · 44 km (envoyé via Notion)", sheet.description
    assert_equal [ 44 ], imp.km_already_reimbursed.map { |k| k[:km] }
  end

  test "la description est bornée à 140 caractères" do
    importer.run([ row(title: "x" * 300) ])
    assert_equal Timesheet::NOTE_MAX, timesheets_of(@project).sole.description.length
  end

  test "ignore → rien n'est créé, compté à part" do
    imp = importer
    imp.run([ row(status: "ignore") ])

    assert_equal 0, imp.report.created
    assert_equal 1, imp.ignored
    assert_empty timesheets_of(@project)
  end

  test "membre inconnu → créateur de l'import, marqueur en tête de description et de titre" do
    imp = importer
    imp.run([ row(member_email: "inconnu@example.com", notion_member: "Inconnu") ])

    sheet = timesheets_of(@project).sole
    assert_equal @creator, sheet.user
    assert_match(/\A\[Notion : inconnu@example.com\]/, sheet.description)
    assert_match(/\A\[Notion : inconnu@example.com\]/, sheet.recording.title)
    assert_equal [ "inconnu@example.com" ], imp.summary[:unmatched_members]
  end

  test "rejeu = zéro doublon" do
    imp = importer
    rows = [ row, row(status: "facture") ]
    imp.run(rows)
    imp2 = importer
    imp2.run(rows)

    assert_equal 2, timesheets_of(@project).count
    assert_equal 0, imp2.report.created
    assert_equal 2, imp2.report.unchanged
  end

  test "doublon probable (même personne, jour, heures, hors chaîne Notion) → laissé de côté et listé" do
    Timesheet.compose_for!(project: @project, creator: @creator,
                           sheet: Timesheet.new(user: users(:two), worked_on: "2026-03-02", hours: 2.5))
    imp = importer
    imp.run([ row ])

    assert_equal 0, imp.report.created
    assert_equal 1, imp.duplicates.size
    assert_equal 1, timesheets_of(@project).count
  end

  test "jumelle déclarée distincte (distinct_from) → la ligne Notion est créée quand même" do
    twin = Timesheet.compose_for!(project: @project, creator: @creator,
                                  sheet: Timesheet.new(user: users(:two), worked_on: "2026-03-02", hours: 2.5))
    imp = importer
    imp.run([ row(distinct_from: [ twin.id ]) ])

    assert_equal 1, imp.report.created
    assert_empty imp.duplicates
    assert_equal 2, timesheets_of(@project).count
  end

  test "chaîne legacy : la ligne existante est corrigée (statut, personne, projet), pas dupliquée" do
    other = @hub.projects.create!(kind: "design", name: "Ancien projet", creator: @creator)
    existing = Timesheet.compose_for!(project: other, creator: @creator,
                                      sheet: Timesheet.new(user: @creator, worked_on: "2025-04-02", hours: 2, billable: true)).recordable
    LegacyRef.link!("timesheets", "4242", existing)

    imp = importer
    imp.run([ row(worked_on: "2025-04-02", hours: 2, status: "benevole", km: 30, km_status: "À envoyer", legacy_table: "timesheets", legacy_id: "4242") ])

    existing.reload
    assert_equal 30, existing.kilometers
    assert_equal 0, imp.report.created
    assert_equal 1, Timesheet.where(worked_on: "2025-04-02").count
    assert_not existing.billable
    assert_equal users(:two), existing.user
    assert_equal @project, existing.recording.bucket
    assert_equal "#{users(:two).display_name} · 2.0 h", existing.recording.title
    assert_equal [ %i[billable user kilometers project] ], imp.corrections.map { |c| c[:changes] }
    assert_equal existing, LegacyRef.for("notion_timesheets", imp.corrections.sole[:notion_id]).new_record

    # rejeu : plus rien à corriger
    imp2 = importer
    imp2.run([ row(worked_on: "2025-04-02", hours: 2, status: "benevole", km: 30, km_status: "À envoyer", legacy_table: "timesheets", legacy_id: "4242") ])
    assert_empty imp2.corrections
  end

  test "projet hors hub → ligne skippée et journalisée, jamais bloquante" do
    imp = importer
    imp.run([ row(project_id: 0), row ])

    assert_equal 1, imp.report.created
    assert_equal 1, imp.report.skipped
    assert_match(/projet 0 introuvable/, imp.report.errors.sole[:error])
  end
end
