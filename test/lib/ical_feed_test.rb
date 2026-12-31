require "test_helper"

# #820 — nos flux iCal exportaient des événements décharnés : UID, SUMMARY,
# DTSTART, DTEND, LOCATION, et rien d'autre. Un événement importé dans Google
# Agenda perdait son lien visio et son chemin de retour vers Terranova, alors
# que `meeting_url` et `reminder_times` existaient depuis longtemps côté modèle.
#
# Les assertions PARSENT le flux plutôt que d'y chercher des sous-chaînes : un
# `assert_includes` sur "DESCRIPTION:" passerait même si la ligne atterrissait
# hors du VEVENT, ou après END:VEVENT.
class IcalFeedTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle",
                              access: "all_access", creator: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
  end

  def poser(title:, starts_at:, **attrs)
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, **attrs),
                       title: title)
  end

  # Découpe le flux en VEVENT, chacun rendu comme la liste de ses lignes.
  def vevents(stream)
    rows = stream.split("\r\n")
    events = []
    current = nil
    rows.each do |l|
      current = [] if l == "BEGIN:VEVENT"
      current << l if current
      if l == "END:VEVENT"
        events << current
        current = nil
      end
    end
    events
  end

  # Les propriétés de L'ÉVÉNEMENT s'arrêtent au premier BEGIN:VALARM — une VALARM
  # porte sa PROPRE ligne DESCRIPTION, et un helper naïf rendait celle-là. Piège
  # trouvé en écrivant ces tests : l'assertion « pas de DESCRIPTION » lisait la
  # description d'une alarme et se croyait fondée.
  def field(vevent, name)
    finish = vevent.index("BEGIN:VALARM") || vevent.size
    row = vevent.first(finish).find { |x| x.start_with?("#{name}:") }
    row&.sub("#{name}:", "")
  end

  test "la DESCRIPTION porte le lien visio EN PREMIÈRE LIGNE, puis les notes" do
    rec = poser(title: "Comité de pilotage", starts_at: 3.days.from_now.change(hour: 14),
                location: "https://meet.jit.si/semisto")
    rec.recordable.notes = "<div>Ordre du jour : semis, budget</div>"
    rec.recordable.save!

    ev = vevents(IcalFeed.new(name: "Agenda", recordings: [ rec ]).to_s).first
    description = field(ev, "DESCRIPTION")
    assert description, "le VEVENT doit porter une DESCRIPTION"

    first = description.split("\\n").first
    assert_equal "https://meet.jit.si/semisto", first,
      "le lien visio se cherche quand la réunion commence : il passe en tête"
    assert_includes description, "Ordre du jour"
  end

  test "l'URL mène à la fiche dans Terranova, pas au domaine des UID" do
    rec = poser(title: "Chantier", starts_at: 2.days.from_now.change(hour: 9))
    ev = vevents(IcalFeed.new(name: "Agenda", recordings: [ rec ]).to_s).first

    url = field(ev, "URL")
    assert url, "sans URL, l'événement importé n'a aucun chemin de retour"
    assert_includes url, "/schedule_entries/#{rec.id}"
    # `DOMAIN` est le domaine des UID, gelé à dessein — s'il servait ici, un
    # changement d'hôte ferait apparaître les événements en double.
    refute_includes url, IcalFeed::DOMAIN
  end

  test "les VALARM sont RELATIVES — sinon muettes dès la deuxième occurrence" do
    start = 5.days.from_now.change(hour: 10)
    rec = poser(title: "Réunion hebdo", starts_at: start, recurrence: "weekly")
    ev = vevents(IcalFeed.new(name: "Agenda", recordings: [ rec ]).to_s)
      .first

    triggers = ev.select { |l| l.start_with?("TRIGGER:") }.map { |l| l.sub("TRIGGER:", "") }
    assert_equal 3, triggers.size, "reminder_times en donne trois pour un événement horaire"
    assert_includes triggers, "-P1D", "la veille — sans « T », qui n'introduit que la partie horaire"
    assert_includes triggers, "-PT1H", "une heure avant"
    assert_includes triggers, "-PT15M", "un quart d'heure avant"

    # Aucune alarme absolue : une DATE-TIME ne se répéterait pas avec la série.
    refute ev.any? { |l| l.start_with?("TRIGGER;VALUE=DATE-TIME") },
      "une alarme absolue ne se déclencherait qu'à la première occurrence"
  end

  test "chaque VALARM est complète et bien fermée" do
    rec = poser(title: "Visite", starts_at: 4.days.from_now.change(hour: 11))
    ev = vevents(IcalFeed.new(name: "Agenda", recordings: [ rec ]).to_s).first

    assert_equal ev.count { |l| l == "BEGIN:VALARM" }, ev.count { |l| l == "END:VALARM" }
    assert_equal ev.count { |l| l == "BEGIN:VALARM" }, ev.count { |l| l == "ACTION:DISPLAY" }
    # Les alarmes vivent DANS le VEVENT — hors de lui, aucun agenda ne les lit.
    assert_operator ev.index("BEGIN:VALARM"), :>, ev.index("BEGIN:VEVENT")
    assert_operator ev.index("END:VALARM"), :<, ev.index("END:VEVENT")
  end

  test "un événement sans notes ni visio n'émet pas de DESCRIPTION vide" do
    rec = poser(title: "Point rapide", starts_at: 1.day.from_now.change(hour: 8))
    ev = vevents(IcalFeed.new(name: "Agenda", recordings: [ rec ]).to_s).first
    assert_nil field(ev, "DESCRIPTION"), "une DESCRIPTION vide est du bruit"
  end

  test "l'échappement RFC 5545 tient sur la description" do
    rec = poser(title: "Atelier", starts_at: 6.days.from_now.change(hour: 15))
    rec.recordable.notes = "<div>Apporter : sécateur, gants ; bottes</div>"
    rec.recordable.save!

    ev = vevents(IcalFeed.new(name: "Agenda", recordings: [ rec ]).to_s).first
    description = field(ev, "DESCRIPTION")
    assert_includes description, "\\,", "une virgule non échappée coupe le champ en deux"
    assert_includes description, "\;", "un point-virgule non échappé aussi"
  end

  test "la durée RFC se lit dans les deux sens" do
    assert_equal "-PT1H",   IcalFeed.duration(3600)
    assert_equal "-PT15M",  IcalFeed.duration(900)
    assert_equal "-P1D",    IcalFeed.duration(86_400)
    assert_equal "PT30M",   IcalFeed.duration(-1800), "un rappel APRÈS le début"
  end
end
