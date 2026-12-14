require "application_system_test_case"

# #800 — ⇧C place le focus dans le composeur de l'écran. Le raccourci ciblait
# `form trix-editor` : depuis « Lexxy partout » (2026-08-17) plus aucun composeur
# ne porte de `trix-editor`, donc le sélecteur ne matchait RIEN, sur aucun écran.
#
# Ce banc EXIGE un vrai navigateur : le raccourci est du JavaScript, et le focus
# n'existe pas dans une réponse HTML.
class ShortcutFocusComposerTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    # Le hub courant d'une session est la première appartenance de la personne.
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    @project = Project.create!(hub: @hub, name: "Session IT", kind: "academy", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                  recordable: Message.new, title: "Rotation des cultures 2027")
    @message.recordable.update!(body: "<div>Trois parcelles, un cycle de quatre ans.</div>")
  end

  test "⇧C place le focus dans le composeur de commentaire (Lexxy)" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector "[data-testid=comment-form] lexxy-editor"

    # Le focus part de nulle part : c'est bien le raccourci qui le pose.
    page.execute_script("document.activeElement.blur()")

    # ⚠️ Frappe SYNTHÉTIQUE, et c'est mesuré, pas un raccourci de confort : dans
    # ce banc Selenium headless, AUCUN événement clavier réel n'atteint le
    # document. Vérifié en instrumentant `document.addEventListener("keydown")`
    # puis en envoyant « 1 » par `send_keys`, `action.key_down` et
    # `action.send_keys` : la liste des événements vus reste VIDE dans les trois
    # cas, et « 1 » ne navigue pas vers /activity non plus. C'est la keymap
    # entière qui est hors de portée de ce pilote, pas ⇧C.
    #
    # L'événement dispatché entre donc par la MÊME porte que le vrai : le
    # `document.addEventListener("keydown")` de `keyboard_controller`. Tout ce
    # qui est à nous est exercé — `handle`, le filtre de saisie, le `switch`, le
    # sélecteur et le focus. Seule la livraison de la touche par Chrome ne l'est
    # pas, et elle ne nous appartient pas. La vraie frappe est couverte côté
    # Playwright (`e2e/keyboard_shortcuts_check.mjs`), qui, lui, y arrive.
    page.execute_script(<<~JS)
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "C", shiftKey: true, bubbles: true }))
    JS

    # `activeElement` DANS l'éditeur du formulaire de commentaire — Lexxy place le
    # focus sur le contenteditable qu'il enveloppe, d'où le `contains`.
    focus_dans_le_composeur = page.evaluate_script(<<~JS)
      (() => {
        const editeur = document.querySelector("[data-testid=comment-form] lexxy-editor")
        const actif = document.activeElement
        return !!editeur && !!actif && (editeur === actif || editeur.contains(actif))
      })()
    JS
    assert focus_dans_le_composeur,
      "⇧C doit poser le focus dans le composeur de commentaire — le sélecteur ciblait `trix-editor`, mort depuis Lexxy"

    screenshot_fullpage("800-shift-c-focus-composer")
  end

  # Le second test (#800, sections à éditeur riche du formulaire d'événement)
  # est parti le 2026-10-28 avec ces sections : « Notes » et « Compte-rendu —
  # en bref » ont quitté le composer (Michael).
end
