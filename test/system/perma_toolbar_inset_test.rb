require "application_system_test_case"

# #732 — le fil d'Ariane doit avoir le même retrait visuel à gauche que le
# glyphe du ··· à droite (retour Michael 2026-08-18). On MESURE (règle du
# projet : jamais à l'œil) : conteneur `pl-2.5 pr-1`, bouton ··· `w-8` avec
# icône `h-5` centrée → 10 px de chaque côté.
class PermaToolbarInsetTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle mesure", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    # La page d'un document d'un projet ordinaire est celle de l'app React (#294) : la barre v1 se mesure dans
    # une session Academy.
    session = session_academy!(hub: @hub, user: @user)
    vault = session.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @document = Recording.compose!(bucket: session, creator: @user, parent: vault,
                                   recordable: Document.new, title: "Charte")
  end

  test "first crumb and ··· glyph share the same visual inset" do
    sign_in_as @user
    visit document_path(@document)
    assert_selector "[data-testid=perma-crumbs]"

    left, right = page.evaluate_script(<<~JS)
      (() => {
        const bar = document.querySelector('[data-testid=perma-toolbar] > div').getBoundingClientRect()
        const crumb = document.querySelector('[data-testid=perma-crumbs] > *').getBoundingClientRect()
        const svg = document.querySelector('[data-testid=perma-toolbar] [data-testid=overflow-trigger] svg').getBoundingClientRect()
        return [crumb.left - bar.left, bar.right - svg.right]
      })()
    JS
    assert_in_delta right, left, 1.0, "retrait gauche (#{left}px) ≠ retrait droit (#{right}px)"
    assert_in_delta 10.0, left, 1.0
    screenshot_responsive("perma-toolbar-inset")
  end

  test "the left variant (project page) gets the same inset" do
    sign_in_as @user
    visit project_path(@project, ancienne: 1)
    assert_selector "[data-testid=perma-left]"

    inset = page.evaluate_script(<<~JS)
      (() => {
        const bar = document.querySelector('[data-testid=perma-toolbar] > div').getBoundingClientRect()
        const first = document.querySelector('[data-testid=perma-left] > *').getBoundingClientRect()
        return first.left - bar.left
      })()
    JS
    assert_in_delta 10.0, inset, 1.0
  end
end
