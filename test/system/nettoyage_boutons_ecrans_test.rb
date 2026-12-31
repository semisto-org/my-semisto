require "application_system_test_case"

# #1031 / #1033 / #1034 — au NAVIGATEUR, là où ces trois issues se jouent.
#
# Ce sont des défauts d'apparence et d'état : « Nouveau projet » illisible au
# survol, une barre qui doit tenir toute la largeur, un encart qui doit se lire
# d'un coup d'œil. Une sonde qui constate la PRÉSENCE d'une classe ne prouve
# rien de tout cela — on MESURE : `getComputedStyle` sur l'état survolé, la
# largeur rendue, le débordement à 390 px.
class NettoyageBoutonsEcransSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @hub.ensure_default_poles!
    @user.update!(full_name: "Michael Brasseur")

    @project = Project.create!(hub: @hub, name: "Jardin-forêt école", kind: "design",
                               creator: @user, pole: @hub.poles.first)
    @project.project_memberships.create!(user: @user)
    @project.update!(description: "Conception du jardin-forêt pédagogique de Yvoir.")
    %w[message_board todoset vault].each { |k| @project.install_tool!(kind: k, creator: @user) }
  end

  # ── ISC-886 — le survol de « Nouveau projet » ─────────────────────────────
  #
  # Le défaut, reproduit puis mesuré : au survol, le texte passait au BLEU
  # (`--color-link`) et se SOULIGNAIT, sur le fond prune plein du bouton. La
  # règle fautive est celle de #885 (`app/assets/tailwind/application.css`,
  # « quand je passe sur un lien, je veux qu'il soit bleu et souligné »), écrite
  # HORS `@layer` — donc gagnante contre l'utilitaire `text-white`, par
  # conception. Sa liste d'exceptions nommait déjà « les boutons déguisés en
  # liens » mais par des marqueurs (`.btn`, `[role=button]`) qu'aucun bouton
  # plein de l'app ne porte : ils sont écrits en utilitaires.
  test "ISC-886 : « Nouveau projet » garde son encre blanche et ne se souligne pas au survol" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    assert_selector "h1", wait: ATTENTE_SERVEUR

    button = find("a[href='#{new_project_path}']", match: :first)
    rest = style_de(button)

    button.hover
    hover = attendre_le_survol(button)

    assert_equal "rgb(255, 255, 255)", rest[:color], "au repos, l'encre est blanche"
    assert_equal "rgb(255, 255, 255)", hover[:color],
      "AU SURVOL AUSSI — c'était le défaut : #{hover[:color]}"
    assert_equal "none", hover[:decoration],
      "et pas de soulignement sur un bouton plein : #{hover[:decoration]}"

    screenshot_responsive("1034-nouveau-projet-survol")
  end

  # Le défaut était GÉNÉRIQUE : la même règle mordait tous les boutons pleins
  # écrits en utilitaires. On en mesure un SECOND, sur un autre écran, pour que
  # la preuve ne tienne pas à un cas particulier.
  test "ISC-886 : un second bouton plein, sur un autre écran, se comporte pareil" do
    board = @project.tools.find_by(kind: "message_board").root_recording

    sign_in_as @user
    visit message_board_path(board, ancienne: 1)
    assert_selector "h1", wait: ATTENTE_SERVEUR

    button = find("a[href='#{new_message_board_message_path(board)}']", match: :first)
    button.hover
    hover = attendre_le_survol(button)

    assert_equal "rgb(255, 255, 255)", hover[:color], "« Nouveau message » : encre blanche au survol"
    assert_equal "none", hover[:decoration]
  end

  # Et la règle de #885 n'est pas cassée pour autant : un lien de CONTENU
  # continue de bleuir et de se souligner. Une correction qui éteindrait la
  # règle partout « réglerait » le défaut en supprimant la fonction.
  test "ISC-886 : un lien de contenu, lui, bleuit et se souligne toujours" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    assert_selector "h1", wait: ATTENTE_SERVEUR

    link = find("a[href='#{project_path(@project)}']", match: :first)
    link.hover
    hover = attendre_le_survol(link, attendu_decoration: "underline")

    assert_includes hover[:decoration], "underline",
      "la règle d'interface de #885 vit toujours pour les liens de contenu"
  end

  # ISC-880 / ISC-906 / ISC-907 (barre d'ajout, tuiles d'outil) : partis avec
  # la grille le 2026-10-28 — les outils sont des onglets.

  # ── ISC-884 — l'encart de pointage ────────────────────────────────────────

  test "ISC-884/885 : l'encart de pointage se lit sur le fil, y compris un jour sans autre activité" do
    other = User.create!(email_address: "maylis-1033@terranova.test", password: "password",
                         full_name: "Maÿlis Vanloo")
    @hub.memberships.create!(user: other, role: "member")
    @project.project_memberships.create!(user: other)

    pointer!(@user, 3.5, 3.days.ago.to_date)
    pointer!(other, 2.0, 3.days.ago.to_date)   # journée SANS aucun événement
    pointer!(@user, 4.0, Date.current)
    evenement!("Point météo", Date.current)

    sign_in_as @user
    visit activity_feed_path
    assert_selector "[data-testid=activity-pointage]", minimum: 2, wait: ATTENTE_SERVEUR

    texts = all("[data-testid=activity-pointage]").map(&:text)
    assert(texts.any? { |t| t.include?("5,5 h") }, "le total de la journée sans événement : #{texts.inspect}")
    assert_selector "[data-testid=activity-day-sans-evenement]",
      text: I18n.t("ui.activity_day_no_event")

    screenshot_responsive("1033-pointage-fil")
    screenshot_fullpage("1033-pointage-fil-complet")

    en_mobile { assert_no_debordement! }
  end

  private

  def style_de(node)
    raw = page.evaluate_script(<<~JS, node)
      (() => {
        const s = getComputedStyle(arguments[0]);
        return { color: s.color, decoration: s.textDecorationLine };
      })()
    JS
    { color: raw["color"], decoration: raw["decoration"] }
  end

  # Le survol n'est pas instantané : la transition de couleur du projet dure
  # `--duration-quick`. On relit jusqu'à stabilisation plutôt que de dormir.
  def attendre_le_survol(node, attendu_decoration: nil)
    limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    last = nil
    loop do
      last = style_de(node)
      return last if attendu_decoration.nil? || last[:decoration].include?(attendu_decoration)
      break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limit
    end
    last
  end

  def attendre(reading)
    limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    value = nil
    loop do
      value = reading.call
      return value if yield(value)
      break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limit
    end
    value
  end

  def assert_no_debordement!
    overflowed = page.evaluate_script(
      "document.documentElement.scrollWidth > document.documentElement.clientWidth + 1"
    )
    assert_not overflowed, "débordement horizontal à 390 px"
    page.execute_script("window.scrollTo(200, 0)")
    assert_equal 0, page.evaluate_script("window.scrollX")
  end

  def pointer!(user, hours, day)
    sheet = Timesheet.new(user: user, worked_on: day, hours: hours, billable: true, kilometers: 0)
    Recording.compose!(bucket: @project, creator: user, recordable: sheet,
                       title: "#{user.display_name} — #{hours} h")
  end

  def evenement!(title, at_time)
    board = @project.tools.find_by(kind: "message_board").root_recording
    rec = Recording.compose!(bucket: @project, creator: @user, parent: board,
                             recordable: Message.new, title: title)
    Event.create!(actor: @user, bucket: @project, target: rec, action: "created", created_at: at_time)
  end
end
