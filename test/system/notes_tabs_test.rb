require "application_system_test_case"

# « Mes notes » en onglets (2026-11-04, demande de Mohammad), dans le vrai
# panneau de la My Bar : créer un onglet (il s'ouvre en renommage), le nommer,
# y écrire, revenir au premier sans rien perdre, puis le supprimer après
# confirmation.
class NotesTabsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
  end

  test "créer, nommer, écrire, changer d'onglet, supprimer avec confirmation" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    ouvrir_le_tiroir! "[data-testid=tray-notes]"
    assert_selector "[data-testid=notes-tab-active]", text: "Mes notes", wait: ATTENTE_SERVEUR

    find("[data-testid=notes-tab-new]").click
    champ = find("[data-testid=notes-tab-input]", wait: ATTENTE_SERVEUR)
    assert_equal "Nouvelle note", champ.value
    champ.send_keys([ :control, "a" ], "Pépinière", :enter)
    assert_selector "[data-testid=notes-tab-active]", text: "Pépinière", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=notes-tab-link]", text: "Mes notes"
    second = Note.where(user: @user).find_by!(title: "Pépinière")

    find("[data-testid=notes-pad-editor] .lexxy-editor__content").click
    find("[data-testid=notes-pad-editor] .lexxy-editor__content").send_keys("Greffer les pommiers")
    assert_eventually(true) { second.reload.body.to_plain_text.include?("pommiers") }

    find("[data-testid=notes-tab-link]", text: "Mes notes").click
    assert_selector "[data-testid=notes-tab-active]", text: "Mes notes", wait: ATTENTE_SERVEUR
    assert_no_text "Greffer les pommiers"

    find("[data-testid=notes-tab-link]", text: "Pépinière").click
    assert_selector "[data-testid=notes-tab-active]", text: "Pépinière", wait: ATTENTE_SERVEUR
    assert_text "Greffer les pommiers"

    accept_confirm(/Supprimer l'onglet « Pépinière »/) { find("[data-testid=notes-tab-delete]").click }
    assert_selector "[data-testid=notes-tab-active]", text: "Mes notes", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=notes-tab-link]"
    assert_not Note.exists?(second.id)
  end
end
