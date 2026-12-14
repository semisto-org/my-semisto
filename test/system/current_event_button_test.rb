require "application_system_test_case"

# ISC-1268→1272 (#1256) — LE BOUTON FLOTTANT, AU NAVIGATEUR.
#
# Ce que l'intégration ne peut pas prouver : qu'il APPARAÎT tout seul quand
# l'heure arrive, sans qu'on recharge quoi que ce soit ; qu'il ne recouvre ni la
# My Bar ni ses panneaux ouverts ; et qu'il tient dans un téléphone de 390 px.
class CurrentEventButtonSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Pépinière-école", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  test "le bouton mène à la page de l'événement en cours" do
    recording = evenement(titre: "Journée de plantation à la pépinière")

    sign_in_as @user
    visit root_path(ancienne: 1)

    assert_selector "[data-testid=current-event-link]", text: "En cours", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=current-event-title]", text: "Journée de plantation à la pépinière"

    js_click "[data-testid=current-event-link]"
    # `assert_current_path` et non `assert_equal … current_path` : la navigation
    # Turbo n'est pas finie au retour du clic, et une lecture unique du chemin
    # mesurerait la vitesse de Turbo plutôt que la destination du lien.
    assert_current_path schedule_entry_path(recording), wait: ATTENTE_SERVEUR
  end

  # ISC-1272 — L'APPARITION PAR LE TEMPS QUI PASSE, PAS PAR UN RECHARGEMENT.
  #
  # L'horloge du navigateur est reculée de 40 minutes AVANT le premier script de
  # la page : la fenêtre est donc encore à venir POUR LE NAVIGATEUR, et il la
  # garde fermée. On la ramène ensuite de 25 minutes en avant ; le contrôleur
  # Stimulus se réévalue sur SON intervalle (10 s) et l'ouvre tout seul. Rien
  # n'est rechargé — le témoin posé sur `window` avant le décalage est encore là
  # après, et il ne survivrait pas à une navigation.
  #
  # ── #1349 (ISC-1429) — POURQUOI C'EST L'HORLOGE DU NAVIGATEUR QU'ON DÉPLACE ──
  #
  # La version d'avant posait l'événement à `40.minutes.from_now`. Passé 23h20,
  # ces quarante minutes tombent LE LENDEMAIN ; or `CurrentEventsQuery` ne rend
  # que les fenêtres de la journée courante, si bien que le serveur n'envoyait
  # plus rien du tout et que le banc rougissait — le même défaut que celui
  # corrigé côté intégration, sur une bande de quarante minutes par nuit.
  #
  # Ici le remède ne peut PAS être `travel_to` : il y a DEUX horloges, celle du
  # serveur Ruby et celle de Chrome, et figer la première sans la seconde les
  # ferait diverger de plusieurs mois — le bouton ne s'ouvrirait jamais. On pose
  # donc l'événement par le décor le plus sûr qui soit (celui d'`evenement` par
  # défaut, `10.minutes.ago → 50.minutes.from_now`, qui CHEVAUCHE toujours la
  # journée courante quelle que soit l'heure, minuit compris), et c'est
  # l'horloge du NAVIGATEUR — la seule dont parle ISC-1272 — qu'on déplace.
  test "il apparaît tout seul quand l'heure arrive, sans recharger la page" do
    evenement(titre: "Réunion de coordination")

    sign_in_as @user
    decaler_l_horloge_du_navigateur!(-40 * 60 * 1000)
    visit root_path(ancienne: 1)
    # La fenêtre est dans le HTML, mais pour le navigateur elle n'est pas encore
    # ouverte : il lui reste 30 minutes à attendre, et le bouton s'allume 20
    # minutes avant le début.
    assert_selector "[data-testid=current-event-link]", visible: :hidden, wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=current-event-link]", visible: true

    page.execute_script(<<~JS)
      window.__tn_temoin_de_page = "intact";
      const vrai = Date.now.bind(Date);
      Date.now = () => vrai() + 25 * 60 * 1000;
    JS

    assert_selector "[data-testid=current-event-link]", visible: true, text: "Réunion de coordination",
                    wait: ATTENTE_SERVEUR
    assert_equal "intact", page.evaluate_script("window.__tn_temoin_de_page"),
      "la page n'a pas été rechargée — le bouton est apparu par le temps qui passe"
  ensure
    rendre_l_horloge_du_navigateur!
  end

  # 2026-11-27 (Michael) — la pastille vit DANS la My Bar : elle ne couvre plus
  # rien de la page, et tient dans la barre en desktop comme à 390 px.
  test "elle vit dans la My Bar, sans rien recouvrir de la page" do
    evenement(titre: "Réunion d'équipe")

    sign_in_as @user
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=current-event-link]", wait: ATTENTE_SERVEUR
    figer_le_battement!

    verifier_la_geometrie!("desktop")
    en_mobile do
      figer_le_battement!
      verifier_la_geometrie!("mobile 390 px")
    end
  end

  # 2026-11-27 (Michael) — « Bientôt » avant l'heure prévue, puis « En cours »
  # tout seul quand l'heure arrive, sans recharger.
  test "Bientôt avant l'heure prévue, puis En cours quand elle arrive" do
    evenement(titre: "Réunion de coordination")

    sign_in_as @user
    # Pour le navigateur, l'événement commence dans 5 minutes : la fenêtre
    # d'avance (20 min) est ouverte, l'heure n'est pas arrivée.
    decaler_l_horloge_du_navigateur!(-15 * 60 * 1000)
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=current-event-link][data-state=soon]", text: "Bientôt", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=current-event-live]", visible: true

    page.execute_script(<<~JS)
      const vrai = Date.now.bind(Date);
      Date.now = () => vrai() + 10 * 60 * 1000;
    JS
    assert_selector "[data-testid=current-event-link][data-state=live]", text: "En cours", wait: ATTENTE_SERVEUR
    assert_equal "En cours : Réunion de coordination",
      find("[data-testid=current-event-link]")["aria-label"]
  ensure
    rendre_l_horloge_du_navigateur!
  end

  # ISC-1269 — « PAS D'ANIMATION » QUAND ON DEMANDE MOINS DE MOUVEMENT.
  #
  # Chrome headless annonce `prefers-reduced-motion: reduce` par DÉFAUT — c'est
  # ce qui a fait sortir cette preuve : la première version du banc de capture a
  # mesuré `transform: none` là où elle attendait le battement. On garde donc les
  # deux mesures, chacune sous son média émulé.
  test "prefers-reduced-motion coupe le battement, et le bouton reste visible" do
    evenement(titre: "Réunion d'équipe")

    sign_in_as @user
    emuler_mouvement!("reduce")
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=current-event-link]", wait: ATTENTE_SERVEUR

    assert_equal "none", page.evaluate_script(
      "getComputedStyle(document.querySelector('.tn-current-event')).animationName"
    ), "le battement est coupé"
    assert_equal "none", echelle_du_bouton, "…et rien ne bouge"
    # Un signal qui donne la nausée n'est pas un signal — mais un signal
    # invisible n'en est pas un non plus.
    assert_selector "[data-testid=current-event-link]", visible: true
  ensure
    emuler_mouvement!
  end

  # ISC-1269 — L'EFFET SE REGARDE. Deux captures : le repos (0 s du cycle) et le
  # pic (19,5 s). L'animation est FIGÉE à un instant EXACT par l'API Web
  # Animations plutôt qu'attrapée au vol — une capture qui dépend d'attraper 4 %
  # d'un cycle de 20 s est une capture qui rougit une fois sur vingt-cinq.
  test "capture du repos et du pic de l'effet, desktop et mobile" do
    evenement(titre: "Journée de terrain — verger conservatoire")

    sign_in_as @user
    # Sans ça, Chrome headless rend la page en mode « mouvement réduit » et il
    # n'y a tout simplement pas de battement à photographier.
    emuler_mouvement!("no-preference")
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=current-event-link]", wait: ATTENTE_SERVEUR

    figer_le_battement!(ms: 0)
    repos = echelle_du_bouton
    screenshot_responsive("1256-bouton-au-repos")

    figer_le_battement!(ms: 19_500)
    pic = echelle_du_bouton
    screenshot_responsive("1256-bouton-au-pic")

    # Les deux captures montrent bien DEUX états. Sans cette mesure, deux PNG
    # identiques passeraient pour une preuve de l'effet.
    assert_not_equal repos, pic,
      "le pic doit agrandir la pastille — repos #{repos.inspect}, pic #{pic.inspect}"
    # On mesure que la pastille AGRANDIT, et de combien — pas un nombre au
    # millième : la keyframe du pic vaut 1,055, la lecture peut tomber sur la
    # frame voisine.
    echelle = pic[/matrix\(([\d.]+)/, 1].to_f
    assert_operator echelle, :>, 1.03, "au pic, la pastille doit s'agrandir : #{pic.inspect}"
    assert_operator echelle, :<, 1.10, "…et rester un battement, pas un saut : #{pic.inspect}"
  ensure
    emuler_mouvement!
  end

  private

  # ── #1349 — L'HORLOGE DU NAVIGATEUR, DÉPLACÉE AVANT LE PREMIER SCRIPT ───────
  #
  # `Page.addScriptToEvaluateOnNewDocument` et non un `execute_script` après le
  # `visit` : le contrôleur Stimulus lit l'heure dès son `connect()`, si bien
  # qu'un décalage posé après le chargement laisserait une fenêtre où le bouton
  # est visible — et l'assertion « il est encore fermé » deviendrait une course.
  # Même porte CDP que les captures et que l'émulation de média.
  #
  # Le script est RETIRÉ en fin de test : le navigateur est partagé par les tests
  # d'un même worker, et une horloge laissée de travers mentirait au banc
  # suivant. (`Date.now` est bien ce que lit `current_event_controller.js`.)
  def decaler_l_horloge_du_navigateur!(millisecondes)
    reponse = page.driver.browser.execute_cdp(
      "Page.addScriptToEvaluateOnNewDocument",
      source: <<~JS
        (() => {
          const vrai = Date.now.bind(Date);
          Date.now = () => vrai() + (#{millisecondes});
        })();
      JS
    )
    @script_horloge = reponse.is_a?(Hash) ? reponse["identifier"] : nil
  end

  def rendre_l_horloge_du_navigateur!
    return if @script_horloge.nil?

    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: @script_horloge)
    @script_horloge = nil
  end

  # #1349 (ISC-1429) — CES BORNES-LÀ NE PEUVENT PAS FRANCHIR MINUIT EN MAL, et
  # c'est pour ça qu'elles restent relatives ici. `CurrentEventsQuery` garde un
  # événement qui CHEVAUCHE la journée courante : à 00:05 le début (23:55 la
  # veille) est bien ≤ la fin de journée et la fin (00:55) bien ≥ son début ; à
  # 23:55 c'est la fin qui déborde sur demain, et le début reste dans le jour.
  # Dans les deux cas la fenêtre est rendue, et elle n'est jamais refermée
  # (`closes_at` = maintenant + 50 min). Tous les tests de ce fichier s'appuient
  # sur ce décor par défaut ; aucun autre n'écrit ses propres bornes.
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

  # Le média `prefers-reduced-motion`, forcé au navigateur. Chrome headless
  # annonce `reduce` par DÉFAUT : sans cette émulation, aucun banc ne peut
  # distinguer « l'animation est correctement coupée » de « l'animation n'existe
  # pas ». Même porte CDP que les captures (`capturer_cadre!`).
  #
  # Sans argument, l'émulation est RETIRÉE : le navigateur est partagé par les
  # tests d'un même worker, et un média laissé en place mentirait au banc suivant.
  def emuler_mouvement!(valeur = nil)
    features = valeur ? [ { "name" => "prefers-reduced-motion", "value" => valeur } ] : []
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: features)
  end

  # Fige le battement à un point EXACT du cycle, en millisecondes.
  #
  # Par l'API Web Animations et non par un `animation-delay` négatif : avec le
  # délai, le point figé vaut `(instant de la pause + délai) mod 20 s` — il
  # dépend donc de la milliseconde où le script est passé, et deux passes
  # successives ont mesuré 1,044 puis 1,00001. `currentTime` ne dépend de rien.
  # Sans animation (média `reduce`), `getAnimations()` rend une liste vide et le
  # geste ne fait rien — c'est ce qu'on veut pour les bancs de géométrie.
  def figer_le_battement!(ms: 0)
    page.execute_script(<<~JS)
      document.querySelectorAll(".tn-current-event, .tn-current-event-halo").forEach((el) => {
        el.getAnimations().forEach((anim) => { anim.pause(); anim.currentTime = #{ms}; });
      });
    JS
  end

  # `matrix(...)` de la pastille — l'agrandissement du battement, lu au
  # navigateur. C'est ce qui rend les deux captures PROUVÉES différentes plutôt
  # que supposées telles.
  def echelle_du_bouton
    page.evaluate_script("getComputedStyle(document.querySelector('.tn-current-event')).transform")
  end

  def verifier_la_geometrie!(contexte)
    mesure = page.evaluate_script(<<~JS)
      (() => {
        const lien = document.querySelector(".tn-current-event");
        const barre = document.querySelector(".tn-my-bar");
        const b = lien.getBoundingClientRect();
        const m = barre.getBoundingClientRect();
        return { haut: Math.round(b.top), bas: Math.round(b.bottom), gauche: Math.round(b.left),
                 droite: Math.round(b.right), barre_haut: Math.round(m.top), barre_bas: Math.round(m.bottom),
                 dans_la_barre: barre.contains(lien), viewport: window.innerWidth,
                 debordement: Math.round(lien.scrollWidth - lien.clientWidth) };
      })()
    JS

    assert mesure["dans_la_barre"], "#{contexte} : la pastille doit être un élément de la My Bar"
    assert_operator mesure["haut"], :>=, mesure["barre_haut"],
      "#{contexte} : la pastille (haut #{mesure["haut"]}) dépasse au-dessus de la My Bar (#{mesure["barre_haut"]}) et couvrirait la page"
    assert_operator mesure["bas"], :<=, mesure["barre_bas"], "#{contexte} : la pastille déborde sous la barre"
    assert_operator mesure["gauche"], :>=, 0, "#{contexte} : la pastille sort à gauche"
    assert_operator mesure["droite"], :<=, mesure["viewport"], "#{contexte} : la pastille sort du viewport"
    assert_equal 0, mesure["debordement"], "#{contexte} : le titre doit se tronquer, jamais déborder"
  end
end
