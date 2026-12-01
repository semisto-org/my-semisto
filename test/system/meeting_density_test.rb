require "application_system_test_case"

# ISC-1035/1036/1037 (#1113) — LA PAGE DE RÉUNION SE REPLIE SELON SA SAISON, ET
# LA DENSITÉ SE MESURE.
#
# Michael, 2026-09-04 : « La page d'une réunion est assez dense : ordre du jour,
# notes, enregistrement et transcript, compte-rendu, actions, commentaires. On a
# besoin d'améliorer l'interface pour qu'elle soit moins lourde. »
#
# Ce banc tient les trois moitiés de la démonstration :
#
#   1. LA RÈGLE EST APPLIQUÉE — saison par saison, quelles sections arrivent
#      dépliées, lesquelles arrivent repliées. Mesuré à la VISIBILITÉ CALCULÉE et
#      à la HAUTEUR RENDUE, jamais à `assert_selector` : un panneau replié par CSS
#      reste dans le DOM (piège mesuré en #1073, et le même en #1053).
#   2. LE REPLI N'EST PAS UNE SUPPRESSION — une section repliée s'ouvre par son
#      bouton (`js_click`, la parade du dépôt : le clic Selenium se perd sur ce
#      projet, #1073) et montre son contenu.
#   3. LA DENSITÉ EST UN CHIFFRE — hauteur totale de la page rendue, à 1 440 px
#      et à 390 px, dans les trois saisons, imprimée pour être collée dans la PR.
#      « La page paraît plus légère » n'est pas une preuve.
#
# Contre-épreuve : sur le commit de base, aucun de ces déclencheurs n'existe et
# les trois premiers tests sont rouges dès la première mesure.
class MeetingDensityTest < ApplicationSystemTestCase
  # Les six sections repliables, nommées par leur DÉCLENCHEUR : c'est par lui
  # qu'on les retrouve au DOM, et c'est lui qui doit rester atteignable quand la
  # section est repliée.
  SECTIONS = {
    last_time:  "last-time-toggle",
    agenda:     "agenda-toggle",
    notes:      "meeting-notes-section-toggle",
    transcript: "meeting-transcript-toggle",
    minutes:    "meeting-minutes-toggle",
    actions:    "meeting-actions-toggle"
  }.freeze

  BUREAU = [ 1440, 900 ].freeze
  TELEPHONE = [ 390, 844 ].freeze

  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    # Le hub courant d'une session est la première appartenance — même parade que
    # meeting_mode_test / meeting_minutes_test.
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @membre = users(:two)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @orga, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @type = @hub.meeting_types.create!(name: "Semisto Day")

    # L'édition PRÉCÉDENTE, terminée : c'est elle qui fait exister « la dernière
    # fois » sur celle du jour.
    precedente = evenement!("Semisto Day — été", 60.days.ago)
    precedente.update!(meeting_started_at: 60.days.ago, meeting_ended_at: 60.days.ago + 3.hours,
                       minutes: "<h2>Décisions</h2><ul><li>Le devis d'irrigation est signé.</li></ul>")
    precedente.meeting_actions.create!(body: "Recompter la caisse du bar", created_by: @orga, owner: @orga)

    # L'ÉDITION DU JOUR, chargée comme une vraie : six points d'ordre du jour,
    # deux prises de notes, quatre actions, un transcript, un compte rendu. C'est
    # la densité qu'on mesure — une page vide ne dirait rien.
    @entry = evenement!("Semisto Day — automne", 3.hours.from_now)
    @recording = @entry.recording
    6.times do |i|
      @entry.agenda_items.create!(kind: "point", title: "Point #{i + 1} — parcelle sud", owner: @membre,
                                  duration_minutes: 20, position: i)
    end
    Current.user = @membre
    @entry.meeting_notes.create!(user: @membre, body: "<p>Irrigation : demander un second devis.</p>")
    Current.user = @orga
    @entry.meeting_notes.create!(user: @orga, body: "<p>Le déménagement de la pépinière est calé sur octobre.</p>")
    4.times { |i| @entry.meeting_actions.create!(body: "Action relevée n°#{i + 1}", created_by: @orga, owner: @membre) }
    Current.user = nil
    MeetingTranscript.create!(schedule_entry: @entry, created_by: @orga, status: "ready",
                              lines: [ { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." } ])

    sign_in_as @orga
  end

  def evenement!(titre, quand)
    entry = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                               recordable: ScheduleEntry.new(starts_at: quand, ends_at: quand + 3.hours,
                                                             meeting_type: @type),
                               title: titre).recordable
    entry.designate_organizers!([ @orga.id ])
    entry.designate_participants!([ @orga.id, @membre.id ])
    entry
  end

  # Les trois saisons, posées sur l'ÉDITION DU JOUR par les deux seuls
  # horodatages qui les portent.
  def saison!(quoi)
    case quoi
    when :avant   then @entry.update!(meeting_started_at: nil, meeting_ended_at: nil)
    when :pendant then @entry.update!(meeting_started_at: 1.hour.ago, meeting_ended_at: nil)
    when :apres   then @entry.update!(meeting_started_at: 4.hours.ago, meeting_ended_at: 1.hour.ago,
                                      minutes: "<h2>L'essentiel</h2><p>Le cursus tient sa promesse.</p>")
    end
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=event-title]", wait: ATTENTE_SERVEUR
  end

  # Le relevé d'UNE section : ce que le navigateur CALCULE, pas ce que le DOM
  # contient. Un panneau replié garde ses nœuds — seule la mesure l'attrape.
  def releve(declencheur)
    page.evaluate_script(<<~JS)
      (() => {
        const btn = document.querySelector('[data-testid=#{declencheur}]')
        if (!btn) return { present: false }
        const d = btn.closest('[data-controller~="disclosure"]')
        const pan = d && d.querySelector(':scope > [data-disclosure-target="panel"]')
        if (!pan) return { present: true, panneau: false }
        const cs = getComputedStyle(pan)
        const r = pan.getBoundingClientRect()
        return {
          present: true, panneau: true,
          open: d.getAttribute('data-disclosure-open-value'),
          visibility: cs.visibility,
          hauteur: Math.round(r.height),
          inert: !!pan.inert
        }
      })()
    JS
  end

  def assert_repliee(section)
    m = releve(SECTIONS.fetch(section))
    assert m["present"], "la section #{section} n'a pas de déclencheur : on ne pourrait plus la rouvrir"
    assert_equal "false", m["open"], "#{section} devait arriver REPLIÉE (#{m.inspect})"
    assert_equal "hidden", m["visibility"], "#{section} est repliée sur le papier mais CALCULÉE visible (#{m.inspect})"
    assert_equal 0, m["hauteur"], "#{section} repliée mesure encore #{m['hauteur']} px"
    assert m["inert"], "#{section} repliée reste atteignable au clavier"
  end

  def assert_depliee(section)
    m = releve(SECTIONS.fetch(section))
    assert m["present"], "la section #{section} est absente de la page"
    assert_equal "true", m["open"], "#{section} devait arriver DÉPLIÉE (#{m.inspect})"
    assert_equal "visible", m["visibility"], "#{section} dépliée mais calculée invisible (#{m.inspect})"
    assert_operator m["hauteur"], :>, 0, "#{section} dépliée mesure 0 px"
  end

  def assert_absente(section)
    assert_equal false, releve(SECTIONS.fetch(section))["present"],
                 "#{section} ne devrait pas se rendre dans cette saison"
  end

  # ── 1. La règle, saison par saison ──────────────────────────────────────────

  test "AVANT la réunion : on prépare — le transcript arrive replié, le relevé d'actions VIDE aussi" do
    @entry.meeting_actions.destroy_all
    saison! :avant

    assert_depliee :last_time  # où on en était : c'est ça qu'on relit avant
    assert_absente :agenda     # retouche Michael (2026-09-21) : l'ODJ ne se replie plus
    assert_depliee :notes
    assert_repliee :transcript # rien n'a encore été dit
    assert_repliee :actions    # rien à trier
    assert_absente :minutes    # la section ne se rend même pas : rien à rédiger
  end

  # L'exception nommée de `MeetingSectionsHelper` : avant la réunion, un relevé
  # d'actions qui porte déjà quelque chose reste OUVERT. La seule façon de le
  # remplir avant, c'est de reprendre une action de « la dernière fois » — replier
  # le résultat du geste qu'on vient de faire, ce serait le faire disparaître.
  test "AVANT la réunion : le relevé d'actions qui porte déjà quelque chose reste ouvert" do
    saison! :avant

    assert_depliee :actions
    assert_selector "[data-testid=meeting-actions-count]", text: "4 tâches"
  end

  test "PENDANT la réunion : « la dernière fois » se replie, l'ordre du jour et les notes restent ouverts" do
    saison! :pendant

    assert_repliee :last_time
    assert_absente :agenda
    assert_depliee :notes
    # Le relevé d'actions passe en carte VIVANTE dans la sidebar : on ne replie
    # pas ce qu'on est en train d'écrire, donc il n'a pas de déclencheur.
    assert_absente :actions
    assert_absente :minutes
  end

  test "APRÈS la réunion : ordre du jour et notes de séance se replient, compte rendu et actions s'ouvrent" do
    saison! :apres

    assert_absente :agenda     # l'ODJ ne se replie plus (2026-09-21)
    assert_repliee :notes
    assert_repliee :last_time
    assert_depliee :minutes
    assert_depliee :actions
    assert_depliee :transcript
  end

  # ── 2. Replié n'est pas supprimé ────────────────────────────────────────────

  test "une section repliée dit ce qu'elle contient, et s'ouvre au clic" do
    saison! :apres

    # L'en-tête PARLE, même replié : replier en cachant le contenu serait pire
    # que la densité d'avant.
    # Retouche Michael (2026-09-21) : l'ordre du jour ne se replie plus — il
    # se lit toujours, résumé en tête. Ce sont les notes de séance qui portent
    # la preuve du « replié n'est pas supprimé ».
    assert_absente :agenda
    assert_selector "[data-testid=agenda-point]", text: "Point 1 — parcelle sud"
    assert_selector "[data-testid=meeting-notes-section-count]", text: "2 prises de notes"
    assert_repliee :notes

    js_click "[data-testid=meeting-notes-section-toggle]"
    assert_depliee :notes

    # Et le voisin ne bouge pas : ouvrir les notes ne déplie pas « la dernière
    # fois » (le piège exact de #1073, dans l'autre sens).
    assert_repliee :last_time
  end

  # ── 3. ISC-1036 — les participants n'apparaissent qu'une fois ───────────────

  test "la section Participants ne se rend qu'une fois, dans chacune des trois saisons" do
    %i[avant pendant apres].each do |quand|
      saison! quand
      sections = page.evaluate_script(
        "document.querySelectorAll('[data-testid=meeting-participants]').length"
      )
      attendu = quand == :avant ? 0 : 1
      assert_equal attendu, sections,
                   "#{quand} : #{sections} section(s) Participants — les deux points d'appel s'excluent par l'ÉTAT"
      # Et la ligne « Participants » de la fiche s'efface quand la section la dit
      # mieux : deux listes des mêmes gens sous le même intitulé, c'est de la
      # densité pour rien.
      fiches = page.evaluate_script(
        "document.querySelectorAll('[data-testid=event-participants]').length"
      )
      assert_equal (quand == :avant ? 1 : 0), fiches,
                   "#{quand} : la fiche redit les participants alors que la section les montre déjà"
    end
  end

  # ── 4. ISC-1037 — la densité est un chiffre ────────────────────────────────

  # Quatre relevés, pas trois : « avant » se mesure DEUX fois, parce que la règle
  # y a une exception nommée. Sur une réunion dont le relevé d'actions est déjà
  # rempli (quatre reprises de la dernière fois), il reste ouvert et la page ne
  # gagne que la hauteur du transcript ; sur une réunion qu'on vient de poser —
  # le cas ordinaire — le relevé vide se replie aussi. Donner un seul des deux
  # chiffres serait choisir celui qui arrange.
  test "la hauteur de la page, mesurée dans les trois saisons, au bureau et à 390 px" do
    releves = {}
    %i[avant pendant apres avant_vide].each do |quand|
      @entry.meeting_actions.destroy_all if quand == :avant_vide
      saison!(quand == :avant_vide ? :avant : quand)
      releves[quand] = {}
      [ [ :bureau, BUREAU ], [ :telephone, TELEPHONE ] ].each do |nom, taille|
        page.driver.browser.manage.window.resize_to(*taille)
        # La page se remet en place après un redimensionnement : on relit après
        # que la mise en page a repris.
        assert_selector "[data-testid=event-title]", wait: ATTENTE_SERVEUR
        hauteur = page.evaluate_script(
          "Math.max(document.body.scrollHeight, document.documentElement.scrollHeight)"
        ).to_i
        releves[quand][nom] = hauteur
        assert_operator hauteur, :>, 0
        capture!("1113-#{quand}-#{nom}", taille, hauteur)
      end
    end
    page.driver.browser.manage.window.resize_to(*DESKTOP)

    puts "\n── #1113 · hauteur de la page de réunion (px) ──"
    releves.each { |quand, m| puts "  #{quand.to_s.ljust(11)} 1440 px : #{m[:bureau]}   ·   390 px : #{m[:telephone]}" }
    puts ""
  end

  private

  # Capture PLEINE PAGE à une largeur donnée : la fenêtre est portée à la hauteur
  # du document, sans quoi la moitié d'une page dense ne serait pas sur l'image.
  def capture!(nom, taille, hauteur)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.driver.browser.manage.window.resize_to(taille[0], [ hauteur + 80, taille[1] ].max)
    page.execute_script("window.scrollTo(0, 0)")
    page.save_screenshot(dir.join("#{nom}.png").to_s)
    page.driver.browser.manage.window.resize_to(*taille)
  end
end
