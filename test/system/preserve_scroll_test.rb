require "application_system_test_case"

# 2026-11-03 (Michael) : « en cas de boost ou Suivi de la page, on ne remonte
# pas tout en haut de la page ». Les deux gestes redirigent vers la page d'où
# l'on vient ; `app/javascript/preserve_scroll.js` remet la position.
class PreserveScrollTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    @project = Project.create!(hub: @hub, name: "Session défilement", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Un long fil")
    paragraph = "<p>#{"Une forêt comestible se lit lentement. " * 12}</p>"
    @comments = Array.new(12) { |i| @message.comment!(creator: @user, body: "<div>Commentaire #{i + 1}</div>#{paragraph}") }
    @comments.last.boosts.create!(booster: @user, content: "🌱")
  end

  test "removing a boost on a comment low in the page keeps the scroll position" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "[data-testid=comment-boost-chip]", count: 1

    before = scroll_to_center!("[data-testid=comment-boost-chip]")
    # Le ✕ n'apparaît qu'au survol de la pastille ; le survol synthétique du
    # banc ne le révèle pas toujours. On soumet son formulaire comme le ferait
    # le clic : c'est Turbo, et lui seul, qui traite la réponse.
    page.execute_script("document.querySelector('[data-testid=comment-boost-remove]').form.requestSubmit()")

    assert_no_selector "[data-testid=comment-boost-chip]"
    assert_scroll_kept(before)
  end

  test "toggling the follow button at the bottom of the page keeps the scroll position" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "[data-testid=subscription-self-toggle][data-state=on]"

    before = scroll_to_bottom!
    js_click "[data-testid=subscription-self-toggle]"

    assert_selector "[data-testid=subscription-self-toggle][data-state=off]"
    assert_scroll_kept(before)
  end

  # 2026-11-27 (Michael) : « toute autre action JS ». La règle ne dépend plus
  # d'un attribut posé geste par geste : on le retire, la position tient.
  test "any non-GET action that comes back to the same page keeps the scroll position" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "[data-testid=comment-boost-chip]", count: 1
    page.execute_script("document.querySelectorAll('[data-preserve-scroll]').forEach((n) => n.removeAttribute('data-preserve-scroll'))")

    before = scroll_to_center!("[data-testid=comment-boost-chip]")
    page.execute_script("document.querySelector('[data-testid=comment-boost-remove]').form.requestSubmit()")

    assert_no_selector "[data-testid=comment-boost-chip]"
    assert_scroll_kept(before)
  end

  test "posting a comment at the bottom keeps the position and floats the hidden flash" do
    sign_in_as @user
    visit message_path(@message)

    before = scroll_to_bottom!
    page.execute_script(<<~JS)
      const form = document.querySelector("[data-testid=comment-form]")
      const body = document.createElement("input")
      body.type = "hidden"
      body.name = "comment[body]"
      body.value = "<p>Commentaire posté en bas</p>"
      form.appendChild(body)
      form.requestSubmit()
    JS

    assert_text "Commentaire posté en bas"
    assert_scroll_kept(before)
    assert_selector ".t-toast.is-floating", text: I18n.t("flash.comments.added")
  end

  test "opting out with data-preserve-scroll=false goes back to the top" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "[data-testid=comment-boost-chip]", count: 1
    page.execute_script("document.querySelector('[data-testid=comment-boost-remove]').form.dataset.preserveScroll = 'false'")

    scroll_to_center!("[data-testid=comment-boost-chip]")
    page.execute_script("document.querySelector('[data-testid=comment-boost-remove]').form.requestSubmit()")

    assert_no_selector "[data-testid=comment-boost-chip]"
    assert_operator page.evaluate_script("window.scrollY"), :<, 40
  end

  private

  def scroll_to_center!(selector)
    page.execute_script("document.querySelector(arguments[0]).scrollIntoView({ block: 'center' })", selector)
    lire_le_defilement!
  end

  def scroll_to_bottom!
    page.execute_script("window.scrollTo(0, document.documentElement.scrollHeight)")
    lire_le_defilement!
  end

  def lire_le_defilement!
    y = page.evaluate_script("window.scrollY")
    assert_operator y, :>, 300, "la page doit défiler pour que le banc ait un sens"
    y
  end

  # Turbo remet la page en haut, puis le script la replace : on attend que la
  # position revienne, au lieu de lire un instant intermédiaire.
  def assert_scroll_kept(before)
    guard = Time.current + ATTENTE_SERVEUR
    y = nil
    loop do
      y = page.evaluate_script("window.scrollY")
      break if (y - before).abs <= 40 || Time.current > guard

      sleep 0.1
    end
    assert_in_delta before, y, 40, "la position de défilement doit être gardée (avant #{before}, après #{y})"
  end
end
