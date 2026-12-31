require "test_helper"

# G7 — Legacy::NotionCalendarImporter. Données SYNTHÉTIQUES inline imitant le dump
# figé `Reference/notion-calendar-dump.json` (mêmes clés). Hub cible hubs(:wallonie),
# creator users(:one) (admin). Couvre : les 6 cas de routage, l'idempotence, le
# corps de page → notes, le parsing d'heure, le multi-jours, et les participants.
class LegacyNotionCalendarImporterTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
  end

  def import = Legacy::NotionCalendarImporter.new(hub: @hub, creator: @creator)

  # Événement synthétique du dump (clés symboles, comme JSON.parse symbolize_names).
  def event(overrides = {})
    {
      notion_url: "https://app.notion.com/p/#{SecureRandom.hex(16)}",
      libelle: "Événement test", start: "2024-04-05", end: nil, is_datetime: 0,
      heure: nil, lieu: nil, notes_property: nil, types: [], participant_emails: [],
      qui_raw: [],
      relationships: { design: [], formation: [], projet: [], pole: [] },
      page_body_markdown: nil
    }.merge(overrides)
  end

  def design_project(name)
    @hub.projects.create!(kind: "design", name: name, creator: @creator)
  end

  def academy_project(name)
    @hub.projects.create!(kind: "academy", name: name, creator: @creator)
  end

  def entry_titles(project)
    schedule = project.tools.find_by(kind: "schedule").root_recording
    schedule.children.where(recordable_type: "ScheduleEntry").map(&:title)
  end

  # ── Routage : les 6 cas ────────────────────────────────────────────────────

  test "1. relation Design → projet design correspondant (aucun projet créé)" do
    project = design_project("Les Griants")
    imp = import
    imp.run([ event(libelle: "Design day", relationships: { design: [ { id: "x", name: "Les Griants" } ] }) ])

    assert_equal 1, imp.report.created
    assert_equal({ "design_relation" => 1 }, imp.routing)
    assert_empty imp.created_pole_projects
    assert_equal [ "Design day" ], entry_titles(project)
  end

  test "2. relation Formation → projet academy correspondant" do
    project = academy_project("JF Pro 2026")
    imp = import
    imp.run([ event(libelle: "JF Pro — jour 1", relationships: { formation: [ { id: "x", name: "JF Pro 2026" } ] }) ])

    assert_equal({ "formation_relation" => 1 }, imp.routing)
    assert_equal [ "JF Pro — jour 1" ], entry_titles(project)
  end

  test "3. relation Projet → projet correspondant (tout kind)" do
    project = @hub.projects.create!(kind: "circle", name: "Stage CEV 2023", creator: @creator)
    imp = import
    imp.run([ event(libelle: "Stage CEV", relationships: { projet: [ { id: "x", name: "Stage CEV 2023" } ] }) ])

    assert_equal({ "projet_relation" => 1 }, imp.routing)
    assert_equal [ "Stage CEV" ], entry_titles(project)
  end

  test "4. relation Pôle seule → UN projet circle par pôle (créé) + lien Pole" do
    @hub.poles.create!(canonical_key: "design_lab", label: "Design Labs", position: 0)
    imp = import
    imp.run([ event(libelle: "Peer Review", relationships: { pole: [ { id: "x", name: "Design Labs" } ] }) ])

    assert_equal({ "pole_project" => 1 }, imp.routing)
    assert_equal [ "Design Labs" ], imp.created_pole_projects
    project = @hub.projects.find_by(kind: "circle", name: "Design Labs")
    assert project.present?
    assert_equal "design_lab", project.pole&.canonical_key
    assert_equal [ "Peer Review" ], entry_titles(project)
  end

  test "5. aucune relation → heuristique par le Libellé (CA Semisto → Admin & Finances)" do
    imp = import
    imp.run([ event(libelle: "CA Semisto 21/12/2026 (coordi: Eric et Michael)") ])

    assert_equal({ "name_heuristic" => 1 }, imp.routing)
    assert_equal [ "Admin & Finances" ], imp.created_pole_projects
    assert @hub.projects.exists?(kind: "circle", name: "Admin & Finances")
  end

  test "6. rien trouvé → projet fallback « Calendrier Semisto »" do
    imp = import
    imp.run([ event(libelle: "Blabla obscur zzz") ])

    assert_equal({ "fallback_calendrier" => 1 }, imp.routing)
    project = @hub.projects.find_by(kind: "circle", name: "Calendrier Semisto")
    assert project.present?
    assert_equal [ "Blabla obscur zzz" ], entry_titles(project)
  end

  # ── Idempotence ─────────────────────────────────────────────────────────────

  test "rejouer l'import = zéro doublon (idempotence LegacyRef)" do
    design_project("Les Griants")
    events = [
      event(notion_url: "https://app.notion.com/p/aaa", libelle: "A",
            relationships: { design: [ { name: "Les Griants" } ] }),
      event(notion_url: "https://app.notion.com/p/bbb", libelle: "B",
            relationships: { pole: [ { name: "Pépinière-école" } ] })
    ]

    imp1 = import
    imp1.run(events)
    assert_equal 2, imp1.report.created
    total_after_first = Recording.where(recordable_type: "ScheduleEntry").count
    projects_after_first = @hub.projects.count

    imp2 = import
    imp2.run(events)
    assert_equal 0, imp2.report.created
    assert_equal 2, imp2.report.unchanged
    assert_equal total_after_first, Recording.where(recordable_type: "ScheduleEntry").count
    assert_equal projects_after_first, @hub.projects.count, "aucun projet de pôle recréé au rejeu"
  end

  # ── Notes courtes vs page riche (Document enfant) — G9 ──────────────────────

  test "G9 : notes = propriété courte + type/horaire ; le corps de page → Document enfant" do
    body = "# Actions\n- [x] Préparer l'AG\n- [ ] Envoyer la convocation\n\nVoir [le doc](https://ex.org/d)."
    imp = import
    imp.run([ event(libelle: "CA", types: [ "Formations" ], notes_property: "Note libre",
                    page_body_markdown: body,
                    relationships: { pole: [ { name: "Admin & Finances" } ] }) ])

    entry = ScheduleEntry.last

    # Les notes ne portent QUE le petit champ (type + propriété courte), PAS le corps.
    notes = entry.notes.body.to_html
    assert_includes notes, "Type :"
    assert_includes notes, "Formations"
    assert_includes notes, "Note libre"
    refute_includes notes, "Actions", "le corps de page ne doit plus atterrir dans les notes"
    refute_includes notes, "Préparer"

    # La page riche = un Document enfant, avec le corps de page complet.
    assert_equal 1, imp.pages_created
    doc = entry.page
    assert doc.present?, "l'événement doit avoir une page liée"
    assert_equal "Compte-rendu — CA", doc.recording.title
    assert_equal entry.recording, doc.recording.parent
    html = doc.body.body.to_html
    assert_includes html, "Actions"          # titre # → hN
    assert_includes html, "Préparer"         # texte de la case cochée
    assert_includes html, "☑"                # case cochée
    assert_includes html, "☐"                # case décochée
    assert_includes html, "href=\"https://ex.org/d\"" # lien de pièce jointe/doc cliquable
  end

  test "G9 : sans corps de page, aucun Document n'est créé" do
    imp = import
    imp.run([ event(libelle: "Réunion", notes_property: "court",
                    relationships: { pole: [ { name: "Design Labs" } ] }) ])
    assert_equal 0, imp.pages_created
    assert_nil ScheduleEntry.last.page
  end

  test "G9 : rejouer l'import ne duplique pas la page (idempotence)" do
    ev = event(notion_url: "https://app.notion.com/p/page1", libelle: "CA",
               page_body_markdown: "# Ordre du jour\n- point 1",
               relationships: { pole: [ { name: "Admin & Finances" } ] })

    imp1 = import
    imp1.run([ ev ])
    assert_equal 1, imp1.pages_created
    docs_after_first = Recording.where(recordable_type: "Document").count

    imp2 = import
    imp2.run([ ev ])
    assert_equal 0, imp2.pages_created, "aucune page recréée au rejeu"
    assert_equal docs_after_first, Recording.where(recordable_type: "Document").count
  end

  # ── Parsing d'heure & journée entière ──────────────────────────────────────

  test "heure « 9h30 à 17h » pose début/fin et désactive all_day" do
    imp = import
    imp.run([ event(start: "2024-10-15", heure: "9h30 à 17h",
                    relationships: { pole: [ { name: "Design Labs" } ] }) ])
    e = ScheduleEntry.last
    assert_equal false, e.all_day
    assert_equal [ 9, 30 ], [ e.starts_at.hour, e.starts_at.min ]
    assert_equal [ 17, 0 ], [ e.ends_at.hour, e.ends_at.min ]
    # Garde-fou fuseau : l'heure doit être ancrée en Europe/Brussels, pas dans le
    # fuseau système. 9h30 CEST (15/10, DST) = 07:30 UTC. Sur un conteneur en TZ=UTC,
    # l'ancien `Date#to_time` produisait 09:30 UTC (→ 11:30 affiché) : ce test l'aurait
    # attrapé. Assertion en .utc = indépendante du fuseau de la machine de test.
    assert_equal 7, e.starts_at.utc.hour, "l'heure doit être posée dans Time.zone (Brussels), pas en UTC système"
  end

  test "sans heure et is_datetime=0 → journée entière à minuit" do
    imp = import
    imp.run([ event(start: "2024-10-15", heure: nil,
                    relationships: { pole: [ { name: "Design Labs" } ] }) ])
    e = ScheduleEntry.last
    assert_equal true, e.all_day
    assert_equal 0, e.starts_at.hour
  end

  test "heure non parseable (« 2 jours ») conservée en tête des notes" do
    imp = import
    imp.run([ event(start: "2024-04-19", heure: "2 jours",
                    relationships: { pole: [ { name: "Academy" } ] }) ])
    e = ScheduleEntry.last
    assert_equal true, e.all_day
    assert_includes e.notes.body.to_html, "2 jours"
  end

  # ── Multi-jours ─────────────────────────────────────────────────────────────

  test "événement multi-jours (start ≠ end)" do
    imp = import
    imp.run([ event(start: "2026-11-06", end: "2026-11-07",
                    relationships: { pole: [ { name: "Academy" } ] }) ])
    e = ScheduleEntry.last
    assert e.multi_day?, "devrait être multi-jours"
    assert_equal Date.new(2026, 11, 7), e.ends_at.to_date
  end

  # ── Participants ─────────────────────────────────────────────────────────────

  test "participants : membre du hub rattaché, non-membre ignoré" do
    member = User.create!(email_address: "e.renaux@exemple.org", password: "password123", kind: "human")
    @hub.memberships.create!(user: member, role: "member")

    imp = import
    imp.run([ event(libelle: "Design day",
                    participant_emails: [ "e.renaux@exemple.org", "inconnu@ailleurs.exemple.org" ],
                    relationships: { pole: [ { name: "Design Labs" } ] }) ])

    e = ScheduleEntry.last
    assert_equal [ member.id ], e.participants.pluck(:id)
    assert_equal 1, imp.participants_attached
  end
end
