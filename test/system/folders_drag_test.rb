require "application_system_test_case"

# #824 — le geste RÉEL au navigateur, sur la rangée de dossiers de l'accueil :
# glisser une carte projet sur un dossier la range, la glisser sur « Sans
# dossier » l'en sort, et glisser une carte dossier réordonne la rangée.
#
# Le drag & drop HTML5 n'est pas pilotable par le drag natif de Selenium ; on
# synthétise donc les DragEvent avec un vrai DataTransfer — le contrôleur
# Stimulus, le formulaire, le `fetch` et le serveur sont, eux, les vrais.
# Même patron que `todolist_drag_test.rb`.
class FoldersDragTest < ApplicationSystemTestCase
  # Le geste arrêté AU MILIEU : `dragstart` puis `dragover`, sans lâcher. Il vit
  # en constante depuis #1350, pour que les deux `find` qui le nourrissent
  # tiennent sur la même ligne d'appel, sous la reprise partagée.
  GLISSEMENT_SANS_LACHER = <<~JS.freeze
    const [from, to] = [arguments[0], arguments[1]]
    const dt = new DataTransfer()
    from.dispatchEvent(new DragEvent("dragstart", { bubbles: true, cancelable: true, dataTransfer: dt }))
    const rect = to.getBoundingClientRect()
    to.dispatchEvent(new DragEvent("dragover", { clientY: rect.top + 2, clientX: rect.left + 2,
                                                 bubbles: true, cancelable: true, dataTransfer: dt }))
  JS

  setup do
    @user = users(:one)
    # Le hub COURANT par défaut (le premier de ses adhésions) : la session du
    # navigateur n'a pas de porte de bascule à visiter en GET.
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger de Purnode", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @clients = @hub.folders.create!(name: "Clients 2026", icon: "🌱", color: "#6d7a00")
    @interne = @hub.folders.create!(name: "Interne", color: "#5b5781")
    sign_in_as @user
  end

  # La cible est cherchée EN JS, après le `dragstart` : la zone « Sans dossier »
  # n'est révélée que pendant le glissement, donc un `find` Capybara préalable
  # ne la verrait pas. Retourne `true` si la cible était RÉELLEMENT visible au
  # moment du lâcher — c'est ce qui prouve la révélation.
  def drag(from_selector, to_css)
    page.execute_script(<<~JS, find(from_selector), to_css)
      const from = arguments[0]
      const dt = new DataTransfer()
      from.dispatchEvent(new DragEvent("dragstart", { bubbles: true, cancelable: true, dataTransfer: dt }))
      const to = document.querySelector(arguments[1])
      const visible = !!to && to.getClientRects().length > 0
      if (to) {
        const rect = to.getBoundingClientRect()
        const at = { clientY: rect.top + 2, clientX: rect.left + 2, bubbles: true, cancelable: true, dataTransfer: dt }
        to.dispatchEvent(new DragEvent("dragover", at))
        to.dispatchEvent(new DragEvent("drop", at))
      }
      from.dispatchEvent(new DragEvent("dragend", { bubbles: true, dataTransfer: dt }))
      return visible
    JS
  end

  test "une carte projet se glisse dans un dossier, puis en ressort" do
    visit root_path(ancienne: 1)
    assert_selector "[data-testid='folder-card-#{@clients.id}']"
    # L'emoji du dossier est bien rendu sur la carte de la rangée.
    assert_selector "[data-testid='folder-card-#{@clients.id}']", text: "🌱"
    screenshot_fullpage("824-accueil-dossiers")

    # Au repos, la sortie de dossier n'encombre pas la page.
    assert_no_selector "[data-testid='home-unfiled-dropzone']", visible: true

    assert drag("[data-testid='project-card-#{@project.id}']",
                "[data-testid='folder-card-#{@clients.id}']")
    assert_eventually(@clients.id) { @project.reload.folder_id }

    # La sortie : la zone « Sans dossier » n'apparaît QUE pendant le glissement
    # d'une carte projet — le `true` retourné le prouve.
    visit root_path(ancienne: 1)
    assert_selector "[data-testid='project-card-#{@project.id}']"
    assert drag("[data-testid='project-card-#{@project.id}']",
                "[data-testid='home-unfiled-dropzone']"),
           "la zone « Sans dossier » devrait être révélée pendant le glissement"
    assert_eventually(true) { @project.reload.folder_id.nil? }
  end

  test "pendant le glissement, la sortie apparaît et la cible se surligne" do
    visit root_path(ancienne: 1)
    assert_selector "[data-testid='project-card-#{@project.id}']"

    # On s'arrête AU MILIEU du geste : `dragstart` puis `dragover`, sans lâcher.
    # #1350 — les deux captures sont DANS le bloc de reprise : le geste (dragstart
    # puis dragover, sans lâcher) se rejoue entier si l'une des deux meurt, et il
    # ne dépose rien, donc rien ne peut partir deux fois.
    sur_le_noeud_vivant!("glissement de la carte sur le dossier") do
      page.execute_script(GLISSEMENT_SANS_LACHER,
                          find("[data-testid='project-card-#{@project.id}']"),
                          find("[data-testid='folder-card-#{@clients.id}']"))
    end

    assert_selector "[data-testid='home-unfiled-dropzone']", visible: true
    assert_selector "[data-testid='folder-card-#{@clients.id}'].is-drag-over"
    screenshot_fullpage("824-glissement-en-cours")
  end

  test "les dossiers se réordonnent au glisser, et l'ordre survit au rechargement" do
    visit root_path(ancienne: 1)
    assert_equal [ "Clients 2026", "Interne" ], @hub.folders.ordered.map(&:name)

    # « Interne » (second) se dépose sur « Clients 2026 » (premier).
    drag "[data-testid='folder-card-#{@interne.id}']", "[data-testid='folder-card-#{@clients.id}']"
    assert_eventually([ "Interne", "Clients 2026" ]) { @hub.folders.ordered.reload.map(&:name) }

    visit root_path(ancienne: 1)
    cartes = all("[data-folders-board-target='folder']").map { |c| c["data-folder-id"].to_i }
    assert_equal [ @interne.id, @clients.id ], cartes
  end
end
