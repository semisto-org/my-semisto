require "test_helper"

# « Mes notes » en onglets (2026-11-04, demande de Mohammad) : plusieurs notes
# par personne et par hub, qu'on crée, renomme, supprime (avec confirmation) et
# réordonne. L'ancien pad unique devient le premier onglet.
class NotesTabsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "le panneau montre les onglets au-dessus de la barre d'outils, le premier s'appelle « Mes notes »" do
    get my_notes_tray_path
    assert_response :success
    assert_select "turbo-frame#notes-pad" do
      assert_select "[data-testid=notes-tabs] + [data-testid=notes-pad] [data-testid=notes-pad-toolbar]", 1
      assert_select "[data-testid=notes-tab-active]", text: "Mes notes"
      assert_select "[data-testid=notes-tab-new]", 1
      # Un seul onglet : il ne se supprime pas.
      assert_select "[data-testid=notes-tab-delete]", 0
    end
  end

  test "créer un onglet l'ouvre en mode renommage, au bout de la rangée" do
    premier = Note.pad_for(@user, @hub)
    assert_difference -> { Note.where(user: @user, hub: @hub).count }, 1 do
      post my_note_tabs_path
    end
    nouveau = Note.where(user: @user, hub: @hub).ordered.last
    assert_redirected_to my_notes_tray_path(tab: nouveau.id, rename: 1)
    assert_equal "Nouvelle note", nouveau.title
    assert_operator nouveau.position, :>, premier.position

    follow_redirect!
    assert_select "[data-testid=notes-tabs][data-notes-tabs-rename-value=true]"
    assert_select "[data-testid=notes-tab-active]", text: "Nouvelle note"
    assert_select "[data-testid=notes-tab-link]", text: "Mes notes"
    assert_select "[data-testid=notes-tab-delete][title=?]", "Supprimer l'onglet"
    assert_select "form[data-turbo-confirm*=?]", "Nouvelle note"
  end

  test "renommer change le nom sans toucher au contenu ; un nom vide est ignoré" do
    note = Note.add_tab!(@user, @hub, title: "Brouillon")
    note.update!(body: "<p>Liste des semis</p>")

    patch my_note_tab_path(note), params: { note: { title: "  Semis   2027 " } }
    assert_redirected_to my_notes_tray_path(tab: note.id)
    assert_equal "Semis 2027", note.reload.title
    assert_includes note.body.to_s, "Liste des semis"

    patch my_note_tab_path(note), params: { note: { title: "   " } }
    assert_equal "Semis 2027", note.reload.title
  end

  test "l'auto-save écrit dans l'onglet visé, pas dans le premier" do
    premier = Note.pad_for(@user, @hub)
    second = Note.add_tab!(@user, @hub, title: "Pépinière")

    patch my_note_tab_path(second), params: { note: { body: "<p>Greffer les pommiers</p>" } }
    assert_response :no_content
    assert_includes second.reload.body.to_s, "pommiers"
    assert_nil premier.reload.body.body

    get my_notes_tray_path(tab: second.id)
    assert_select "[data-testid=notes-pad][data-notes-pad-url-value=?]", my_note_tab_path(second)
    assert_select "lexxy-editor[value*=?]", "pommiers"
  end

  test "le panneau rouvre le dernier onglet consulté" do
    Note.pad_for(@user, @hub)
    second = Note.add_tab!(@user, @hub, title: "Pépinière")

    get my_notes_tray_path(tab: second.id)
    get my_notes_tray_path
    assert_select "[data-testid=notes-tab-active]", text: "Pépinière"
    get my_notes_path(ancienne: 1)
    assert_select "[data-testid=notes-tab-active]", text: "Pépinière"
  end

  test "supprimer retire l'onglet et son contenu ; le dernier onglet reste" do
    premier = Note.pad_for(@user, @hub)
    second = Note.add_tab!(@user, @hub, title: "À jeter")
    second.update!(body: "<p>Vieux</p>")

    assert_difference -> { Note.count } => -1, -> { ActionText::RichText.count } => -1 do
      delete my_note_tab_path(second)
    end
    assert_redirected_to my_notes_tray_path

    assert_no_difference -> { Note.count } do
      delete my_note_tab_path(premier)
    end
    assert Note.exists?(premier.id)
  end

  test "glisser un onglet le déplace et renumérote la rangée" do
    a = Note.pad_for(@user, @hub)
    b = Note.add_tab!(@user, @hub, title: "B")
    c = Note.add_tab!(@user, @hub, title: "C")

    patch move_my_note_tab_path(c), params: { position: 0 }
    assert_response :no_content
    assert_equal [ c, a, b ], Note.where(user: @user, hub: @hub).ordered.to_a
    assert_equal [ 0, 1, 2 ], Note.where(user: @user, hub: @hub).ordered.pluck(:position)

    get my_notes_tray_path(tab: a.id)
    noms = css_select("[data-testid=notes-tabs] [data-testid^=notes-tab-]").filter_map { |n| n.text.strip.presence if n.name.in?(%w[a span]) && n["role"] == "tab" }
    assert_equal [ "C", "Mes notes", "B" ], noms
  end

  test "les onglets des autres sont hors d'atteinte" do
    autre = users(:two)
    sienne = Note.add_tab!(autre, @hub, title: "Privée")

    patch my_note_tab_path(sienne), params: { note: { body: "<p>pirate</p>" } }
    assert_response :not_found
    delete my_note_tab_path(sienne)
    assert_response :not_found
    patch move_my_note_tab_path(sienne), params: { position: 0 }
    assert_response :not_found
    assert Note.exists?(sienne.id)

    get my_notes_tray_path(tab: sienne.id)
    assert_no_match "Privée", response.body
  end
end
