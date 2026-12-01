require "test_helper"

# ISC-1268→1276 (#1256) — LE BOUTON FLOTTANT VERS L'ÉVÉNEMENT EN COURS, RENDU.
#
# Ce banc regarde le HTML : où le bouton est rendu, où il ne l'est jamais, ce
# qu'il dit, et ce qu'il coûte. Le mouvement et l'horloge locale sont le sujet du
# banc système ; ici on prouve que le premier rendu est déjà juste, SANS
# JavaScript — c'est ce qui rend le bouton vrai au chargement de la page.
class CurrentEventButtonTest < ActionDispatch::IntegrationTest
  include WcagContrastHelper

  # ── #1349 (ISC-1426→1427) — L'INSTANT EST CHOISI, PAS SUBI ──────────────────
  #
  # Ce banc rendait un verdict qui dépendait de l'heure à laquelle on le lançait,
  # parce que toutes ses bornes étaient relatives à l'horloge de la machine alors
  # que `CurrentEventsQuery` ne rend que les fenêtres de la JOURNÉE COURANTE
  # (c'est son contrat, écrit en tête du fichier). Deux exemples mesurés le
  # 2026-09-21, sur `main` pure :
  #
  #   * à 22:30, « avant la fenêtre » pose son événement à `3.hours.from_now`,
  #     donc à 01:30 LE LENDEMAIN : la requête ne le rend pas, l'assertion tombe.
  #     C'est le ROUGE de tous les soirs après 21 h ;
  #   * à 02:30, « après la fin » pose le sien à `4.hours.ago → 3.hours.ago`,
  #     donc 22:30 → 23:30 LA VEILLE : la requête ne le voit même pas (0 ligne
  #     SQL contre 1 en milieu de journée), et le test passe au VERT sans avoir
  #     rien prouvé. Un faux vert est pire qu'un rouge : il ne se signale pas.
  #
  # LE TEMPS EST DONC FIGÉ, une fois, pour tout le fichier. Le geste est celui du
  # reste du dépôt (`organizer_reminder_job_test`, `quiet_email_period_test`) :
  # un littéral lu par `Time.zone.parse`, donc dans le fuseau de l'application
  # (`Europe/Brussels`) et jamais en UTC — un instant posé en UTC se déplacerait
  # d'une ou deux heures selon la saison, c'est le même défaut sous un autre nom.
  #
  # POURQUOI MIDI, ET POURQUOI CE JOUR-LÀ. Les bornes du fichier vont de
  # `4.hours.ago` à `6.hours.from_now` : l'instant doit donc tenir entre 04:00 et
  # 18:00 pour que tout tombe dans la MÊME journée. 12:00 est le centre de cette
  # plage, avec six heures de marge de chaque côté. Le 11 mars 2026 est un
  # mercredi ordinaire, loin des deux bascules d'heure d'été (29/03 et 25/10) :
  # personne n'a à se demander si la journée fait 23 ou 25 heures. Un garde
  # ci-dessous refait ce calcul à chaque run, pour que l'instant ne se fasse pas
  # re-déplacer au premier doute.
  INSTANT = "2026-03-11 12:00".freeze

  setup do
    travel_to instant
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = ecrire_en_tant_que(@user) do
      Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @user)
    end
    @project.project_memberships.find_or_create_by!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ISC-1427 — LE GARDE DE L'INSTANT. Il ne mesure pas le produit, il mesure le
  # banc : si quelqu'un déplace `INSTANT` vers une heure qui fait franchir minuit
  # à l'une des bornes du fichier, il l'apprend ici, en une ligne qui nomme la
  # borne — et non trois mois plus tard, un soir, sur une assertion d'affichage.
  test "l'instant de référence tient toutes les bornes du fichier dans UNE journée" do
    assert_equal instant.to_date, (instant - 4.hours).to_date,
      "la borne la plus ancienne du fichier (`4.hours.ago`) bascule sur la veille depuis #{INSTANT}"
    assert_equal instant.to_date, (instant + 6.hours).to_date,
      "la borne la plus lointaine du fichier (`6.hours.from_now`) bascule sur le lendemain depuis #{INSTANT}"
  end

  test "pendant l'événement, le bouton est rendu sur une page quelconque" do
    recording = evenement(titre: "Chantier à la pépinière")

    get root_path
    assert_response :success

    assert_select "[data-testid=current-event-dock]"
    assert_select "a[data-testid=current-event-link][href=?]", schedule_entry_path(recording) do |liens|
      lien = liens.first
      assert_nil lien["hidden"], "la fenêtre en cours est rendue VISIBLE, pas masquée"
      # ISC-1275 — le nom accessible dit CE QUI est en cours, titre compris.
      assert_equal "En cours : Chantier à la pépinière", lien["aria-label"]
      # ISC-1276 — le libellé vient de `config/locales/fr.yml`, pas d'une chaîne
      # en dur : on le compare à la clé, jamais au texte recopié.
      assert_includes lien.text, I18n.t("current_event.label")
      assert_includes lien.text, "Chantier à la pépinière"
      assert_equal "live", lien["data-state"]
    end
  end

  # 2026-11-27 (Michael) — la pastille vit DANS la My Bar, elle ne flotte plus
  # au-dessus de la page.
  test "la pastille est rendue dans la rangée de la My Bar" do
    evenement
    get root_path
    assert_select "[data-testid=my-bar] .tn-my-bar-rangee > [data-testid=current-event-dock] a[data-testid=current-event-link]"
    assert_select "[data-testid=current-event-dock]", 1
  end

  # 2026-11-27 (Michael) — « Ça affiche "En cours" même lorsque l'événement n'a
  # pas encore commencé. » Dans les 20 minutes d'avance, elle dit « Bientôt ».
  test "avant l'heure prévue, dans la fenêtre d'avance, la pastille dit Bientôt" do
    recording = evenement(debut: 10.minutes.from_now, fin: 70.minutes.from_now, titre: "Réunion de 12h10")

    get root_path
    assert_select "a[data-testid=current-event-link][href=?]", schedule_entry_path(recording) do |liens|
      lien = liens.first
      assert_nil lien["hidden"], "la fenêtre est ouverte 20 minutes avant"
      assert_equal "soon", lien["data-state"]
      assert_equal "Bientôt : Réunion de 12h10", lien["aria-label"]
      assert_equal "En cours : Réunion de 12h10", lien["data-aria-live"],
        "le libellé « En cours » est déjà rendu pour que l'horloge locale bascule seule"
      assert_select lien, "[data-testid=current-event-soon]", text: I18n.t("current_event.soon")
      assert_select lien, "[data-testid=current-event-live]", text: I18n.t("current_event.label")
    end
  end

  test "le bouton est un LIEN, pas un bouton JS" do
    evenement
    get root_path
    assert_select "[data-testid=current-event-dock] a[href]"
    assert_select "[data-testid=current-event-dock] button", 0
  end

  # ISC-1272 — AVANT LA FENÊTRE, LE LIEN EST BIEN DANS LE HTML, MAIS `hidden`.
  # C'est le cœur du mécanisme : le serveur rend les fenêtres de la JOURNÉE, et
  # l'horloge locale les ouvre à l'heure dite. Quelqu'un qui reste deux heures
  # sur le même écran voit donc le bouton apparaître tout seul à H-20, sans
  # rechargement et sans un seul sondage réseau.
  test "avant la fenêtre, le lien est rendu mais masqué — c'est l'horloge locale qui l'ouvrira" do
    recording = evenement(debut: 3.hours.from_now, fin: 4.hours.from_now)

    get root_path
    assert_response :success
    assert_select "a[data-testid=current-event-link][href=?]", schedule_entry_path(recording) do |liens|
      assert_equal "hidden", liens.first["hidden"], "hors fenêtre, le lien ne s'affiche pas"
    end
  end

  test "après la fin, plus rien du tout dans le HTML — une fenêtre refermée ne rouvre pas" do
    evenement(debut: 4.hours.ago, fin: 3.hours.ago)

    get root_path
    assert_response :success
    assert_select "[data-testid=current-event-dock]", 0
  end

  # 2026-11-27 (Michael) — « faire ressortir visuellement l'événement en cours »
  # dans le panneau Agenda de la My Bar et sur le calendrier.
  test "le panneau Agenda de la My Bar fait ressortir l'événement en cours" do
    evenement(titre: "Réunion en cours")
    evenement(debut: 3.hours.from_now, fin: 4.hours.from_now, titre: "Plus tard")

    get my_events_tray_path
    assert_response :success
    en_cours = css_select("[data-testid=tray-row][data-ongoing]")
    assert_equal 1, en_cours.size, "seul l'événement commencé ressort"
    assert_includes en_cours.first.text, "Réunion en cours"
    assert_select en_cours.first, "[data-testid=tray-row-ongoing]", text: /En cours/
  end

  test "le calendrier fait ressortir l'événement en cours, en agenda comme en grille" do
    evenement(titre: "Réunion en cours")
    evenement(debut: 3.hours.from_now, fin: 4.hours.from_now, titre: "Plus tard")

    get calendar_path(view: "agenda", month: "2026-03")
    assert_response :success
    assert_select "[data-testid=agenda-event][data-ongoing]", 1
    assert_select "[data-testid=agenda-event][data-ongoing] [data-testid=agenda-event-ongoing]", text: /En cours/
    assert_select "[data-testid=agenda-event][data-ongoing]", text: /Réunion en cours/

    get calendar_path(view: "calendar", month: "2026-03")
    assert_response :success
    assert_select "[data-testid=cal-event][data-ongoing] [data-testid=cal-event-ongoing]", minimum: 1
    assert_select "[data-testid=cal-event][data-ongoing]", text: /Plus tard/, count: 0
  end

  # ── ISC-1270 — un seul bouton visible, jamais une pile ──────────────────────

  test "trois événements en cours : UN seul lien visible, celui commencé le plus récemment" do
    evenement(debut: 3.hours.ago, fin: 2.hours.from_now, titre: "Le plus ancien")
    recent = evenement(debut: 5.minutes.ago, fin: 2.hours.from_now, titre: "Le plus récent")
    evenement(debut: 1.hour.ago, fin: 2.hours.from_now, titre: "Celui du milieu")

    get root_path
    assert_response :success

    visibles = css_select("a[data-testid=current-event-link]").reject { |a| a["hidden"] }
    assert_equal 1, visibles.size, "trois événements en cours, un seul bouton"
    assert_equal schedule_entry_path(recent), visibles.first["href"]
    # Les trois sont bien rendus : c'est l'ARBITRAGE qui est prouvé, pas un
    # filtre qui en aurait écarté deux.
    assert_select "a[data-testid=current-event-link]", 3
  end

  # ── ISC-1271 — pas de bouton sur la page de l'événement lui-même ────────────

  test "sur la page de l'événement en cours, le bouton n'est pas rendu" do
    recording = evenement

    get schedule_entry_path(recording)
    assert_response :success
    assert_select "a[data-testid=current-event-link]", 0
  end

  test "sur la page d'un AUTRE événement, le bouton reste rendu" do
    en_cours = evenement(titre: "Réunion en cours")
    autre = evenement(debut: 5.hours.from_now, fin: 6.hours.from_now, titre: "Plus tard")

    get schedule_entry_path(autre)
    assert_response :success
    assert_select "a[data-testid=current-event-link][href=?]", schedule_entry_path(en_cours)
  end

  # 2026-10-28 (Michael : « les pastilles réunion en cours ne s'affichent pas
  # quand on est dans une autre lentille de l'app ») — le layout des lentilles
  # rend le même bouton que le layout `application`.
  test "pendant l'événement, le bouton est rendu dans une lentille aussi" do
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    recording = evenement(titre: "Réunion d'équipe")

    get "/contacto/contacts"
    assert_response :success
    assert_select "[data-testid=current-event-dock] a[data-testid=current-event-link][href=?]", schedule_entry_path(recording)
  end

  # ── ISC-1273 — là où il ne vit pas ──────────────────────────────────────────

  test "AUCUN bouton sur le mur de projection" do
    recording = evenement

    get schedule_entry_projection_path(recording)
    assert_response :success
    assert_select "[data-testid=current-event-dock]", 0,
      "un bouton qui bat toutes les 20 secondes sur un écran projeté en réunion serait une plaie"
  end

  test "AUCUN bouton sur l'écran de connexion" do
    evenement
    delete session_path

    get new_session_path
    assert_response :success
    assert_select "[data-testid=current-event-dock]", 0
  end

  # ── ISC-1275 — le contraste, MESURÉ sur les tokens qui font foi ─────────────
  #
  # Les valeurs ne sont pas recopiées ici : `WcagContrastHelper` les LIT dans
  # `application.css`. Un token éclairci casse la mesure au lieu de la laisser
  # mentir. L'app n'a qu'un thème (clair) — il n'y en a donc qu'un à mesurer.
  test "le texte et le point d'état contrastent assez avec la pastille" do
    pastille = token("feuille-200")
    barre = token("bar")

    assert_operator contraste(barre, pastille), :>=, 4.5,
      "« En cours » à l'encre de la barre sur la pastille feuille : seuil WCAG AA pour du texte"
    assert_operator contraste(token("feuille-600"), pastille), :>=, 3.0,
      "le point d'état est un objet graphique : seuil WCAG 1.4.11"
    assert_operator contraste("#ffffff", barre), :>=, 4.5,
      "« Bientôt » en blanc sur la barre (pastille translucide) : seuil AA"
    assert_operator contraste(pastille, barre), :>=, 3.0,
      "le point « Bientôt » et la pastille « En cours » se détachent de la barre"
  end

  # ── ISC-1274 — ce que ça coûte à chaque page ────────────────────────────────

  # LA MESURE, PAS LE JUGEMENT À L'ŒIL. Deux choses sont prouvées ici, et la
  # seconde est celle qui compte vraiment :
  #
  #   1. le rendu du bouton ne fait qu'UN aller-retour vers le calendrier — une
  #      seule requête touche `schedule_entries`, quel que soit le nombre
  #      d'événements du jour (pas de N+1 à travers les fenêtres) ;
  #   2. le nombre total de requêtes ne bouge pas d'un événement à l'autre : la
  #      mesure est faite QU'IL Y AIT OU NON un événement en cours, donc le coût
  #      est constant et payé une fois.
  #
  # ÉCART MESURÉ AVEC L'ÉTAT D'AVANT LA FEATURE (partial retiré du layout) :
  # l'accueil passe de 35 à 37 requêtes. La seconde n'est pas la nôtre — c'est
  # le `Membership.exists?(role: "admin")` que `Project.accessible_to` exécute
  # pour décider de la branche d'accès, et qu'on paie en réutilisant la règle
  # d'accès du projet au lieu de la recopier en SQL. Sur une page de contenu
  # elle est déjà émise deux fois avant nous (mesuré sur `/activity`) : c'est une
  # lecture indexée `LIMIT 1`, pas un balayage. Le choix est assumé — une seule
  # règle d'accès pour toute l'app vaut mieux qu'un `exists?` de moins.
  test "le rendu du bouton ne fait QU'UN aller-retour vers le calendrier, et le coût est constant" do
    get root_path # première visite : caches de schéma et de vue chauds
    sans_evenement, _ = mesurer { get root_path }

    evenement(titre: "Première")
    evenement(debut: 5.minutes.ago, fin: 40.minutes.from_now, titre: "Deuxième")
    evenement(debut: 2.hours.from_now, fin: 3.hours.from_now, titre: "Troisième")
    avec_evenements, requetes = mesurer { get root_path }

    assert_select "[data-testid=current-event-dock]", 1, "le décor doit bien rendre le bouton"

    calendrier = requetes.count { |sql| sql.include?("schedule_entries") }
    assert_equal 1, calendrier,
      "trois fenêtres dans la journée, UNE requête — sinon c'est un N+1 sur chaque page de l'app"

    assert_equal sans_evenement, avec_evenements,
      "le coût du bouton ne dépend pas du nombre d'événements du jour " \
      "(#{sans_evenement} sans, #{avec_evenements} avec trois)"
  end

  private

  # L'instant de référence, relu à chaque appel plutôt que gelé dans une
  # constante : `Time.zone` n'est sûr qu'une fois l'application chargée, et une
  # constante calculée au chargement du fichier dépendrait de l'ordre des
  # `require`.
  def instant = Time.zone.parse(INSTANT)

  def evenement(debut: 10.minutes.ago, fin: 50.minutes.from_now, titre: "Réunion d'équipe")
    recording = ecrire_en_tant_que(@user) do
      Recording.compose!(
        bucket: @project, creator: @user, parent: @schedule,
        recordable: ScheduleEntry.new(starts_at: debut, ends_at: fin),
        title: titre
      )
    end
    recording.recordable.schedule_entry_participants.create!(user: @user)
    recording
  end

  # Le compteur de requêtes, écrit ici plutôt qu'emprunté : Rails 8.1 n'expose
  # pas `assert_queries_count` à l'`ActiveSupport::TestCase` de l'application
  # (même constat que `ping_unread_counts_test`). Rend le compte ET le SQL, pour
  # qu'une mesure puisse dire QUELLES requêtes, pas seulement combien.
  def mesurer
    requetes = []
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      next if charge[:name] == "SCHEMA" ||
              charge[:sql].to_s.match?(/\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i)
      requetes << charge[:sql].to_s
    end
    yield
    [ requetes.size, requetes ]
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement)
  end
end
