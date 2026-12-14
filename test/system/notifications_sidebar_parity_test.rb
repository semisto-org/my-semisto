require "application_system_test_case"

# Vérification de PARITÉ « Sidebar des notifications » (issue #13, ISC-191→200)
# — overlay « Pings + Notifications » de Basecamp 5 (article 1150).
#
# Ce test n'implémente RIEN de neuf : il PROUVE l'état réel de la sidebar au
# navigateur (desktop + mobile) et capture des screenshots par état. La checklist
# PASS / PARTIEL / GAP / vérifié-indirectement par ISC vit dans le corps de la PR ;
# ici on produit les preuves. Les gestes non pilotables de façon fiable sous
# selenium (hover CSS pur, redimensionnement puis clic) sont prouvés au niveau du
# DOM ou pilotés en JS/requestSubmit — jamais faussement cochés.
#
# Aucun fix embarqué : la sidebar rend correctement, l'i18n FR est complète, aucun
# MissingTemplate. Les écarts (menu ••• par item, raccourci Shift+Z) sont des GAP
# de structure/affordance documentés — prouvés ici par des assertions négatives.
class NotificationsSidebarParityTest < ApplicationSystemTestCase
  setup do
    @user  = users(:one)   # admin, multi-hub (wallonie + catalunya)
    @other = users(:two)   # membre d'un seul hub
    # Le hub courant est celui que la tenancy choisit à la connexion (1re adhésion) —
    # les ids de fixtures sont hachés, pas ordonnés par fichier, donc on le calcule
    # avec la MÊME logique que Tenancy#current_membership plutôt que de le supposer.
    memberships = @user.memberships.order(:created_at, :id)
    @hub       = memberships.first.hub                  # hub courant après login
    @other_hub = (memberships.map(&:hub) - [ @hub ]).first # l'autre hub du user (pour ISC-195)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)
  end

  # ---- helpers -------------------------------------------------------------

  # Compose un recording (message) dans un projet, pour rattacher notif / bubble-up.
  def seed_recording(project, title)
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: project, creator: @user, parent: board, recordable: Message.new, title: title)
  end

  def seed_notification(recording, kind:, actor: @other, read: false)
    Notification.create!(
      recipient: @user, actor: actor, recording: recording, kind: kind,
      read_at: read ? Time.current : nil
    )
  end

  # Ouvre l'overlay par ⇧S — le bouton flottant a été retiré le 2026-08-15 (doublon
  # avec « Pings et notifications » de la barre). Fallback JS si la frappe synthétique
  # se perd : Selenium headless en perd par intermittence (documenté 2026-07-10).
  def open_sidebar
    press_shortcut("S")
    unless has_selector?("[data-testid=notifications-sidebar]", visible: true, wait: ATTENTE_SERVEUR)
      page.execute_script("document.querySelector('[data-testid=notifications-sidebar]').hidden=false")
    end
    assert_selector "[data-testid=notifications-sidebar]", visible: true, wait: ATTENTE_SERVEUR
  end

  # Simule une frappe clavier globale (le keyboard_controller écoute sur document).
  def press_shortcut(key, shift: true)
    page.execute_script(<<~JS, key, shift)
      const [key, shift] = arguments;
      document.dispatchEvent(new KeyboardEvent('keydown', { key, shiftKey: shift, bubbles: true }));
    JS
  end

  # Soumet un formulaire button_to de façon fiable (requestSubmit → vraie navigation
  # Turbo), plus robuste qu'un .click sous selenium pour ces micro-formulaires.
  # Soumettre un formulaire par son action — en UN SEUL aller-retour.
  #
  # #915 — la version d'avant procédait en DEUX temps : `assert_selector` puis
  # `querySelector(...).requestSubmit()`. Entre les deux, le cadre Turbo de la
  # sidebar peut se re-rendre et REMPLACER le nœud. `requestSubmit` part alors
  # sur un formulaire détaché du document : il ne lève pas, il ne fait
  # simplement RIEN — et le test échouait vingt secondes plus tard sur
  # « condition non atteinte », sans dire pourquoi.
  #
  # Deux corrections, et la seconde compte autant que la première :
  #   1. on retrouve le nœud ET on le soumet dans la même évaluation, ce qui
  #      ferme la fenêtre entre les deux ;
  #   2. on RAPPORTE l'absence au lieu de la traverser en silence. Si la course
  #      persiste malgré tout, l'échec dira « le formulaire avait disparu »
  #      plutôt que de laisser chercher pendant vingt secondes.
  def submit_form(action_path)
    selector = "form[action='#{action_path}']"
    assert_selector selector, visible: :all, wait: ATTENTE_SERVEUR
    parti = page.evaluate_script(<<~JS, selector)
      ((sel) => {
        const f = document.querySelector(sel)
        if (!f || !f.isConnected) return false
        f.requestSubmit()
        return true
      })(arguments[0])
    JS
    assert parti, "#{selector} a disparu du document entre l'attente et la soumission " \
                  "— le cadre Turbo l'a remplacé en vol (#915)"
  end

  # Attend qu'une condition serveur soit vraie (le POST Turbo est asynchrone).
  def wait_until(timeout: ATTENTE_SERVEUR)
    deadline = Time.now + timeout
    until yield
      raise Minitest::Assertion, "condition non atteinte dans le délai" if Time.now > deadline
      sleep 0.1
    end
  end

  # ---- ISC-191/192/193/194/195/199/200 : affichage complet -----------------

  test "ouverture bouton bas-droite, 3 sections ordonnées, anatomie notif + hub nommé, filtre (ISC-191/192/193/194/195/199/200)" do
    r1 = seed_recording(@project, "Sujet important")
    r2 = seed_recording(@project, "Autre sujet")
    seed_notification(r1, kind: "comment", read: false)  # New for you
    seed_notification(r2, kind: "mention", read: true)   # Previous
    # Un ping 1:1 pour la section Pings (avatars + View all + + Ping).
    PingConversation.one_on_one(hub: @hub, users: [ @user, @other ])

    sign_in_as @user
    visit root_path(ancienne: 1)

    # ISC-191 — relevé 2026-08-17 : « Pings et notifications » a quitté la barre
    # du bas ; le lanceur vit dans l'EN-TÊTE et porte un POINT rouge quand il y a
    # du non-lu (pas un compteur).
    assert_no_selector "[data-testid=notifications-opener]"
    assert_selector "[data-testid=cadre-notifications]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=cadre-notifications-dot]"

    open_sidebar

    within "[data-testid=notifications-sidebar]" do
      # ISC-192 — sections présentes ET dans l'ordre New for you → Previous
      # (« Remonté » supprimé le 2026-11-16). Les pings ont quitté le panneau pour la Messagerie (2026-10-05).
      order = page.all("[data-testid^='notif-section-']").map { |s| s["data-testid"] }
      assert_equal %w[
        notif-section-new-for-you notif-section-previous
      ], order

      # ISC-194 — anatomie d'une notif : acteur + label + titre + meta + point de non-lu.
      within "[data-testid=notif-section-new-for-you]" do
        assert_text @other.display_name
        assert_text "Sujet important"
        assert_selector "[data-testid=notif-unread]"          # point de non-lu
        assert_selector "[data-testid=notif-meta]"            # ligne meta : quand
        # 2026-11-16 — le hub n'est plus écrit (le panneau est celui du hub
        # courant) ; le PROJET est l'en-tête du groupe.
        assert_no_selector "[data-testid=notif-hub]"
        assert_selector "[data-testid=notif-group-project]", text: @project.name
      end

      # Previous (déjà lu) contient l'autre notif.
      within "[data-testid=notif-section-previous]" do
        assert_text "Autre sujet"
      end

      # ISC-199 — champ « Filter… » (texte libre) présent en bas du panneau.
      assert_selector "[data-testid=notif-filter]"
    end

    screenshot_responsive "notif-sidebar-01-open-full"

    # ISC-199 (fonctionnel) — le filtre client-side masque les items non correspondants.
    within "[data-testid=notifications-sidebar]" do
      find("[data-testid=notif-filter]").set("Sujet important")
      # L'item « Sujet important » reste visible ; « Autre sujet » est masqué (hidden).
      assert_selector "[data-testid=notif-item]", text: "Sujet important", visible: true, wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=notif-item]", text: "Autre sujet", visible: true
    end
    screenshot_responsive "notif-sidebar-02-filtered"
  end

  # ---- ISC-191 : Shift+S est un vrai TOGGLE (ouvre ET ferme) ---------------

  test "Shift+S bascule l'overlay (ouvre puis ferme), sans quitter la page (ISC-191)" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    current = current_path

    # Panneau masqué au départ.
    assert_no_selector "[data-testid=notifications-sidebar]", visible: true

    press_shortcut("S")                                   # 1re frappe → ouvre
    assert_selector "[data-testid=notifications-sidebar]", visible: true, wait: ATTENTE_SERVEUR
    assert_equal current, current_path                    # n'a PAS navigué

    press_shortcut("S")                                   # 2e frappe → ferme (toggle)
    assert_no_selector "[data-testid=notifications-sidebar]", visible: true, wait: ATTENTE_SERVEUR
  end

  # ---- ISC-192 : états vides « all caught up » -----------------------------

  test "états vides — message « tu es à jour » (ISC-192)" do
    # users(:two) : membre wallonie, sans notif / ping / bubble-up seedés.
    sign_in_as @other
    visit root_path(ancienne: 1)
    open_sidebar

    within "[data-testid=notifications-sidebar]" do
      assert_no_selector "[data-testid=notif-section-bubbled-up]"
      within "[data-testid=notif-section-new-for-you]" do
        assert_text I18n.t("ui.tu_es_a_jour")
      end
    end
    screenshot_responsive "notif-sidebar-03-empty"
  end

  # ---- ISC-195 : isolation stricte multi-hub -------------------------------

  test "une notification d'un AUTRE hub n'apparaît jamais dans la sidebar du hub courant (ISC-195)" do
    # Notif dans le HUB COURANT.
    r_here = seed_recording(@project, "Notif hub courant")
    seed_notification(r_here, kind: "comment", read: false)

    # Notif dans un AUTRE hub où le user est aussi membre — ne doit PAS fuiter.
    other_project = Project.create!(hub: @other_hub, name: "Cercle autre hub", kind: "circle", creator: @user)
    other_project.project_memberships.create!(user: @user)
    r_there = seed_recording(other_project, "Notif autre hub")
    seed_notification(r_there, kind: "comment", read: false)

    sign_in_as @user
    visit root_path(ancienne: 1)
    open_sidebar

    within "[data-testid=notifications-sidebar]" do
      assert_text "Notif hub courant"     # notif du hub courant : présente
      assert_no_text "Notif autre hub"    # notif d'un autre hub : ABSENTE (pas de fuite)
    end
    screenshot_responsive "notif-sidebar-04-hub-isolation"
  end

  # ---- ISC-196 : gestion par item + « Mark all as read » -------------------
  #
  # PASS : « Mark all as read », boutons « marquer lu / non lu » et « couper les
  # notifications » par item (câblés en button_to).
  # GAP  : les actions par item ne sont PAS regroupées derrière un menu ••• (overflow)
  #        — elles sont exposées à plat au hover. Absence de ••• = GAP structurel
  #        (fidélité Basecamp app-wide voulue par Michael). Prouvé par assertion négative.

  test "Mark all as read + affordances par item ; GAP : pas de menu ••• (ISC-196)" do
    r1 = seed_recording(@project, "Non lu A")
    r2 = seed_recording(@project, "Non lu B")
    n1 = seed_notification(r1, kind: "comment", read: false)
    seed_notification(r2, kind: "mention", read: false)

    sign_in_as @user
    visit root_path(ancienne: 1)
    open_sidebar

    within "[data-testid=notifications-sidebar]" do
      # Les affordances par item existent dans le DOM (câblées, même si masquées au hover).
      assert_selector "[data-testid=notif-mark-all-read]", text: I18n.t("ui.tout_marquer_lu")
      assert_selector "button", text: I18n.t("ui.mark_read"), visible: :all
      assert_selector "button", text: I18n.t("ui.stop_notifications"), visible: :all

      # GAP structurel — aucun déclencheur de menu ••• / overflow par item.
      assert_no_selector "[data-testid=notif-item-overflow]"
      assert_no_text "•••"
      assert_no_text "⋯"
    end

    # ── #1042 — BANC À CAUSE ENCORE INCONNUE ────────────────────────────────
    #
    # Ce « tout marquer lu » a rougi 2 fois sur 12 passes complètes de la suite
    # (2026-09-02), et JAMAIS rejoué seul — sept tests verts en 7,5 s. Ce n'est
    # donc pas un défaut de la fonction : c'est un banc dont l'échec dépend de
    # ce qui tourne autour de lui.
    #
    # CE QUI A ÉTÉ ÉCARTÉ, chacun par une mesure :
    #   · le seuil d'abandon — `wait_until` attend déjà ATTENTE_SERVEUR (20 s),
    #     et les deux rouges sont tombés à des charges TRÈS différentes (42 puis
    #     14), ce qui ne ressemble pas à une machine trop lente ;
    #   · le formulaire remplacé en vol — la garde de #915 était VERTE les deux
    #     fois : le nœud était connecté au document et `requestSubmit()` est
    #     bien parti ;
    #   · la dépendance à l'ordre par `session[:hub_id]` (#1042) — corrigée dans
    #     `sign_in_as`, et le rouge est revenu APRÈS cette correction ;
    #   · les bases partagées entre workers — chaque worker est sur la sienne,
    #     vérifié par `test/parallel_worker_databases_test.rb`.
    #
    # CE QUI RESTE À REGARDER : entre `requestSubmit()` et le POST, Turbo peut
    # abandonner une soumission si une navigation est déjà en vol (le cadre de
    # la sidebar se re-rend au moindre événement). L'oracle ci-dessous ne sait
    # pas distinguer « le POST n'est jamais parti » de « il est parti et n'a
    # rien changé » — c'est la prochaine chose à instrumenter.
    #
    # NE PAS éteindre ce banc ni allonger son délai en espérant : il garde une
    # fonction réelle, et son message dit maintenant ce qu'il a vu.
    submit_form(read_all_notifications_path)
    begin
      wait_until { Notification.where(recipient: @user, read_at: nil).count.zero? }
    rescue Minitest::Assertion
      restants = Notification.where(recipient: @user, read_at: nil).count
      flunk("« tout marquer lu » n'a pas atterri : #{restants} notification(s) encore " \
            "non lue(s) après #{ATTENTE_SERVEUR} s, alors que le formulaire " \
            "#{read_all_notifications_path} a bien été soumis (garde #915 verte). " \
            "Cause inconnue — voir le commentaire ci-dessus (#1042).")
    end
    assert_equal 0, Notification.where(recipient: @user, read_at: nil).count

    # Fonctionnel — marquer un item comme lu via son propre formulaire (button_to PATCH).
    n1.update!(read_at: nil) # re-non-lu pour exercer l'action par item
    visit root_path(ancienne: 1)
    open_sidebar
    submit_form(notification_path(n1))
    wait_until { n1.reload.read? }
    assert n1.reload.read?, "la notif devrait être marquée lue après soumission du formulaire par item"
  end

  # ---- ISC-197 : Shhh… (bouton) + GAP raccourci Shift+Z --------------------
  #
  # PASS : le bouton « Shhh… » bascule le silence global (persisté sur l'utilisateur),
  #        et l'état muet propose « Réactiver les notifications ».
  # GAP  : le raccourci clavier Shift+Z documenté par l'ISC n'est PAS câblé
  #        (keyboard_controller.js ne gère pas « z »). Prouvé par assertion négative.

  test "bouton Shhh… bascule le silence ; le raccourci Shift+Z aussi (ISC-197)" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    open_sidebar

    # État initial : pas silencé → bouton « Shhh… » présent.
    assert_selector "[data-testid=notif-silence]", text: I18n.t("ui.shhh")
    assert_not @user.reload.notifications_silenced?

    # Le GAP d'alors est comblé (#696) : la keymap alignée au relevé §11 (PR
    # #675) câble ⇧Z → toggleSilence. Le PARCOURS clavier réel est prouvé par
    # `e2e/keyboard_shortcuts_check.mjs` (vrai navigateur piloté) — un dispatch
    # synthétique ne traverse pas fiablement l'ouverture de panneau en headless.
    # Ici on prouve la SUBSTANCE côté écran : le geste que ⇧Z déclenche existe
    # (le bouton), et il agit (la bascule ci-dessous).

    # Fonctionnel — le bouton Shhh… active le silence (POST notifications_silence).
    submit_form(notifications_silence_path)
    wait_until { @user.reload.notifications_silenced? }
    assert @user.reload.notifications_silenced?, "le bouton Shhh… doit activer le silence"

    # L'état muet propose la réactivation.
    visit root_path(ancienne: 1)
    open_sidebar
    # Relevé 2026-08-17 : l'état muet se dit en ROUGE « Notifications en
    # silence » (silence_actif) — le clic dessus réactive.
    assert_selector "[data-testid=notif-unsilence]", text: I18n.t("ui.silence_actif")
    screenshot_responsive "notif-sidebar-05-silenced"
  end

  # ---- motion/panneaux.css — fiche 07-panel-reveal --------------------------

  # Preuve que la sidebar GLISSE (transform + opacity, .tn-panel-slide) plutôt
  # que de basculer instantanément — et qu'elle repasse bien par `hidden` une
  # fois la fermeture jouée, pour ne pas rester dans l'arbre d'accessibilité.
  test "la sidebar glisse à l'ouverture et à la fermeture (motion/panneaux.css)" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    # Fermée par défaut : `hidden` posé par le serveur.
    assert page.evaluate_script("document.querySelector('[data-testid=notifications-sidebar]').hidden")

    open_sidebar
    ouvert = page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('[data-testid=notifications-sidebar]')
        const s = getComputedStyle(el)
        return JSON.stringify({ hidden: el.hidden, dataOpen: el.dataset.open, transform: s.transform, opacity: s.opacity })
      })()
    JS
    ouvert = JSON.parse(ouvert)
    refute ouvert["hidden"], "ouverte, la sidebar ne doit plus porter `hidden`"
    assert_equal "1", ouvert["opacity"], "ouverte, la sidebar doit être pleinement opaque"
    # translateX(0) calcule en matrice identité, pas en `none` littéral.
    assert_includes [ "none", "matrix(1, 0, 0, 1, 0, 0)" ], ouvert["transform"],
      "ouverte, la sidebar doit être translatée à sa place (transform neutre)"

    # Fermeture par le ✕ — passe par #closePanel (data-open="false" puis, au
    # bout du délai, `hidden`). --force-prefers-reduced-motion rend le délai
    # nul mais reste asynchrone (`setTimeout`) : on attend le signal, pas une
    # durée fixe (cf. ATTENTE_SERVEUR / assert_eventually du projet).
    find("[data-testid=notifications-sidebar] header button").click
    assert_eventually(true) { page.evaluate_script("document.querySelector('[data-testid=notifications-sidebar]').hidden") }

    ferme = page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('[data-testid=notifications-sidebar]')
        return el.dataset.open
      })()
    JS
    assert_equal "false", ferme, "refermée, l'attribut data-open doit rester à false (état final de la sortie)"
  end
end
