require "application_system_test_case"

# ISC-1347→1356 (#1274) — LA SIDEBAR QUI NE RECHARGE PLUS RIEN, AU NAVIGATEUR.
#
# Michael, 2026-09-17 : « Quand on marque une notification "lue", la page
# complète est rechargée, ce qui n'est pas user-friendly. L'utilisateur doit
# comprendre en un coup d'œil de quoi il s'agit. »
#
# L'absence de rechargement ne se prouve PAS en test unitaire : un flux
# `turbo_stream` bien formé ne dit rien de ce que le navigateur en fait. L'oracle
# est donc posé DANS la page, avant le geste — `window.__marque` — et relu après.
# Un rechargement l'aurait emporté avec la fenêtre. On tient en plus l'URL et le
# panneau ouvert, parce qu'un `turbo:load` peut survenir sans changer l'URL.
class NotifSidebarSansRechargementTest < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @moi.update!(full_name: "Michael Brasseur")
    @hub = @moi.memberships.order(:created_at, :id).first.hub
    @moi.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")

    @autre = User.create!(email_address: "camille-1274@terranova.test",
                          password: "password-1274-9876", full_name: "Camille Dubois")
    Membership.create!(user: @autre, hub: @hub, role: "member")

    @projet = Project.create!(hub: @hub, name: "Verger du bas", kind: "circle", creator: @moi)
    [ @moi, @autre ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
    board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @moi)
    @sujet = Recording.compose!(bucket: @projet, creator: @autre, parent: board.root_recording,
                                recordable: Message.new, title: "Point météo de la semaine")
  end

  def notifier(kind, minutes)
    Notification.create!(recipient: @moi, actor: (@autre unless %w[reminder transcript_ready].include?(kind)),
                         recording: @sujet, kind: kind, hub: @hub, created_at: minutes.minutes.ago)
  end

  def ouvrir_la_sidebar
    visit root_path(ancienne: 1)
    # L'événement RÉEL (celui de ⇧S et du lanceur) : le clic Capybara sur un
    # bouton fixe n'est pas fiable sous selenium.
    page.execute_script("document.dispatchEvent(new CustomEvent('notifications-sidebar:toggle'))")
    assert_selector "[data-testid=notifications-sidebar]:not([hidden])", wait: ATTENTE_SERVEUR
  end

  # L'oracle du « pas de rechargement » : un marqueur posé dans la fenêtre. Turbo
  # émet `turbo:load` à chaque visite ; on compte aussi les émissions, parce
  # qu'un rechargement de page peut très bien rendre la même URL.
  def poser_le_marqueur!
    page.execute_script(<<~JS)
      window.__marque = 1
      window.__turboLoads = 0
      document.addEventListener("turbo:load", () => { window.__turboLoads += 1 })
    JS
  end

  def marqueur_intact!(quoi)
    assert_equal 1, page.evaluate_script("window.__marque"),
      "#{quoi} : le marqueur a disparu — la page a été rechargée"
    assert_equal 0, page.evaluate_script("window.__turboLoads"),
      "#{quoi} : un `turbo:load` a été émis — Turbo a rejoué la page"
    assert page.has_selector?("[data-testid=notifications-sidebar]:not([hidden])", wait: 0),
      "#{quoi} : la sidebar s'est refermée"
  end

  # Le ✕ et le ••• sont à `opacity: 0` au repos sur desktop, et Selenium juge
  # qu'un élément à opacité nulle n'est PAS affiché : `find` ne le trouverait
  # pas. On pose donc le focus — `group-focus-within` les révèle exactement comme
  # le survol, et c'est le chemin CLAVIER, celui qu'on veut de toute façon tenir.
  def reveler_les_actions!(id)
    page.execute_script("document.querySelector('#{id} [data-testid=overflow-trigger]').focus()")
    attendre_opacite!("#{id} [data-testid=notif-actions]", 1.0, "le focus révèle le •••")
  end

  def opacite(selecteur)
    page.evaluate_script(<<~JS)
      (() => {
        const noeud = document.querySelector("#{selecteur}")
        return noeud ? parseFloat(getComputedStyle(noeud).opacity) : null
      })()
    JS
  end

  # L'opacité TRANSITIONNE (`transition-opacity`, 150 ms) : lue dans la frame qui
  # suit le focus — ou le changement de viewport, qui déclenche la même
  # transition — elle rend une valeur INTERMÉDIAIRE. La première écriture de ce
  # banc lisait une fois et comparait à 1,0 : elle mesurait la vitesse de
  # l'animation, pas la règle CSS. On attend donc la valeur, avec le seuil
  # d'abandon partagé du projet.
  def attendre_opacite!(selecteur, cible, quoi)
    fin = Time.current + ATTENTE_SERVEUR
    valeur = nil
    loop do
      valeur = opacite(selecteur)
      break if valeur && (valeur - cible).abs < 0.01
      break if Time.current > fin

      sleep 0.05
    end
    assert_in_delta cible, valeur.to_f, 0.01, "#{quoi} — opacité mesurée : #{valeur.inspect}"
  end

  # ── ISC-1350 / ISC-1354 — marquer lue depuis la ligne ─────────────────────

  test "ISC-1349/1350 — le ✕ au survol marque lue, la ligne déménage, rien ne recharge" do
    n = notifier("comment", 2)
    sign_in_as @moi
    ouvrir_la_sidebar

    id = "##{ActionView::RecordIdentifier.dom_id(n)}"
    assert_selector "[data-testid=notif-section-new-for-you] #{id}"
    url_avant = page.current_url
    poser_le_marqueur!

    # Le ✕ est RÉVÉLÉ par le survol : sous `sm:` il est à `opacity: 0` et le
    # survol le ramène à 1. Capybara juge « visible » sur `display`, jamais sur
    # l'opacité — l'oracle doit donc être la valeur calculée.
    actions = "#{id} [data-testid=notif-actions]"
    assert_equal 0.0, opacite(actions), "au repos, les actions sont escamotées (desktop)"
    page.execute_script(<<~JS, find(id, visible: :all))
      arguments[0].dispatchEvent(new MouseEvent("mouseover", { bubbles: true }))
    JS
    page.execute_script("document.querySelector('#{id} [data-testid=notif-mark-read]').focus()")
    attendre_opacite!(actions, 1.0, "le focus clavier révèle les actions comme le survol")

    js_click "#{id} [data-testid=notif-mark-read]"

    assert_selector "[data-testid=notif-section-previous] #{id}", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=notif-section-new-for-you] #{id}"
    assert n.reload.read?

    marqueur_intact!("marquer lue")
    assert_equal url_avant, page.current_url, "l'URL n'a pas bougé"

    # ISC-1350 — PAS DE DOUBLON avec la diffusion : l'onglet reçoit et sa réponse
    # et son propre broadcast, et Turbo dédoublonne par `id` en insérant.
    assert_equal 1, page.evaluate_script("document.querySelectorAll('#{id}').length"),
      "la ligne existe UNE seule fois dans le document"
  end

  test "ISC-1351 — « Tout marquer lu » vide la section et range les lignes, sur place" do
    notifier("comment", 2)
    notifier("assignment", 5)
    sign_in_as @moi
    ouvrir_la_sidebar

    assert_selector "[data-testid=notif-section-new-for-you] [data-testid=notif-item]", count: 2
    poser_le_marqueur!

    js_click "[data-testid=notif-mark-all-read]"

    assert_selector "[data-testid=notif-section-new-for-you] [data-testid=notif-empty]",
      text: I18n.t("ui.tu_es_a_jour"), wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=notif-section-new-for-you] [data-testid=notif-item]"
    assert_selector "[data-testid=notif-section-previous] [data-testid=notif-item]", count: 2
    # Le bouton s'en va avec la liste qu'il vient de vider.
    assert_no_selector "[data-testid=notif-mark-all-read]"
    marqueur_intact!("tout marquer lu")
  end

  # ── ISC-1353 — Chut… ──────────────────────────────────────────────────────

  test "ISC-1353 — « Chut… » remplace le pied, sans recharger" do
    sign_in_as @moi
    ouvrir_la_sidebar

    assert_selector "[data-testid=notif-silence]"
    poser_le_marqueur!

    js_click "[data-testid=notif-silence]"

    assert_selector "[data-testid=notif-unsilence]", wait: ATTENTE_SERVEUR
    assert @moi.reload.notifications_silenced?
    marqueur_intact!("chut")
  end

  # ── ISC-1347 — six familles côte à côte ───────────────────────────────────

  test "ISC-1347 — six familles donnent six tuiles distinctes" do
    %w[comment mention todo_added document reminder hill_chart].each_with_index do |kind, i|
      notifier(kind, i + 1)
    end
    sign_in_as @moi
    ouvrir_la_sidebar

    assert_selector "[data-testid=notif-section-new-for-you] [data-testid=notif-tile]", count: 6
    familles = page.all("[data-testid=notif-section-new-for-you] [data-testid=notif-tile]")
                   .map { |t| t["data-famille"] }
    assert_equal 6, familles.uniq.size,
      "six familles côte à côte : #{familles.inspect} — c'est le critère de Michael, " \
      "distinguer sans lire le verbe"

    screenshot_responsive("1274-familles")
  end

  # ── ISC-1348/1349 — le téléphone ──────────────────────────────────────────

  test "ISC-1348 — à 390 px rien ne déborde et les actions sont visibles sans survol" do
    n = notifier("comment", 2)
    sign_in_as @moi
    ouvrir_la_sidebar

    id = "##{ActionView::RecordIdentifier.dom_id(n)}"
    begin
      # `resize_window` ment (#1215) : seule l'émulation d'appareil donne une
      # mise en page de 390 px CSS.
      emuler_viewport!(390, 844, dpr: MOBILE_DPR, mobile: true)

      assert_equal 0, page.evaluate_script("window.scrollX").to_i,
        "quelque chose déborde en largeur à 390 px"
      # Pas de survol sur un téléphone : le ✕ et le ••• sont TOUJOURS là.
      attendre_opacite!("#{id} [data-testid=notif-actions]", 1.0,
        "sous `sm:`, les actions ne dépendent plus d'un survol qui n'existe pas")

      # ISC-1349 — le conteneur `overflow-y-auto` de la sidebar ROGNE les menus
      # près du bord : on mesure au point, on ne relit pas le CSS.
      dessus = page.evaluate_script(<<~JS)
        (() => {
          const bouton = document.querySelector("#{id} [data-testid=notif-mark-read]")
          const r = bouton.getBoundingClientRect()
          const sous = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2)
          return sous && bouton.contains(sous) ? "ok" : (sous ? sous.outerHTML.slice(0, 120) : "rien")
        })()
      JS
      assert_equal "ok", dessus, "le ✕ est recouvert ou rogné : #{dessus}"

      capturer_cadre!(Rails.root.join("tmp/screenshots/1274-mobile.png").to_s,
                      { "x" => 0, "y" => 0, "width" => 390, "height" => 844 })
    ensure
      rendre_la_fenetre_au_desktop!
    end
  end
end
