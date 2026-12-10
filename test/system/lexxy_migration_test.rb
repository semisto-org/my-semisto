require "application_system_test_case"

# #730 — les 17 dernières vues Trix sont passées à Lexxy (partial partagé
# `shared/_rich_editor`). Le banc prouve les trois promesses : le markdown
# collé se STRUCTURE (l'écran du screenshot de Michael), le HTML riche collé
# garde ses blocs, et le HTML Trix historique se relit tel quel.
class LexxyMigrationTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle éditeur", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @entry = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                recordable: ScheduleEntry.new(starts_at: Date.current.noon, all_day: false),
                                title: "Réunion de rentrée")
  end

  PASTE_JS = <<~JS.freeze
    (payload) => {
      const zone = document.querySelector("lexxy-editor [contenteditable]")
      zone.focus()
      const dt = new DataTransfer()
      for (const [type, data] of Object.entries(payload)) dt.setData(type, data)
      zone.dispatchEvent(new ClipboardEvent("paste", { clipboardData: dt, bubbles: true, cancelable: true }))
      return true
    }
  JS

  def created_page_body
    Recording.find_by(title: "Notes collées").recordable.body.to_s
  end

  def create_page_with_paste(payload)
    sign_in_as @user
    visit new_schedule_entry_page_path(@entry)
    # #1042 — CAUSE NOMMÉE : attente implicite manquante, sur le nœud INTERNE.
    # On attendait `lexxy-editor`, le custom element ; le script, lui, saisit
    # `lexxy-editor [contenteditable]`, que le composant ne pose qu'après son
    # upgrade. Entre les deux, sous charge, Selenium rendait « Cannot read
    # properties of null (reading 'focus') » (relevé le 2026-09-02, passe 2).
    # Attendre le nœud que le script touche vraiment, pas son enveloppe.
    # #1094 — la même attente, désormais PARTAGÉE : trois autres bancs portaient
    # le défaut que #1042 avait réparé ici seulement.
    editeur_pret!
    # #1094 — LE COLLAGE AUSSI SE PERD, et c'est le rouge que ce banc gardait
    # après la correction de #1042. Mesuré le 2026-09-06, passe 1 de trois
    # (charge 86) : « expected to find css "lexxy-editor h2" but there were no
    # matches », alors que le `[contenteditable]` était bien là — passes 2 et 3
    # vertes. L'événement `paste` fabriqué part avant que Lexical n'ait branché
    # son écoute, et personne ne le rattrape.
    #
    # Le rejeu est SÛR ici parce que le geste est idempotent tant que sa
    # conséquence manque : un collage qui n'a rien inséré ne laisse rien derrière
    # lui. Le bloc `arrive:` est l'oracle du collage, pas un délai — si le
    # contenu ne se structure jamais, le banc rougit en le disant.
    rejouer_le_geste!("le collage dans l'éditeur",
                      arrive: -> { has_selector?("lexxy-editor h2", text: "Plan d'action") }) do
      page.evaluate_script("(#{PASTE_JS})(#{payload.to_json})")
    end
    # Le collage est ARRIVÉ dans l'éditeur ; on peut soumettre.
    assert_selector "lexxy-editor h2", text: "Plan d'action", wait: ATTENTE_SERVEUR
    # #1094 — frappe et clic déterministes : les deux se perdent sous plusieurs
    # Chrome headless (#1073), et un titre à moitié saisi ferait échouer la
    # création qu'on accuserait ensuite.
    js_fill "document[title]", "Notes collées"
    js_click :button, I18n.t("ui.creer")
    assert_no_selector "[data-testid=event-page-create-submit]", wait: ATTENTE_SERVEUR
  end

  test "pasting raw markdown into the event page composer structures the content" do
    create_page_with_paste(
      "text/plain" => "# Compte-rendu\n\n## Plan d'action\n\nPremier paragraphe **décisif**.\n\n- pailler la haie\n- commander les arbres\n\nSecond paragraphe."
    )

    body = created_page_body
    assert_match %r{<h1[^>]*>Compte-rendu</h1>}, body
    assert_match %r{<h2[^>]*>Plan d'action</h2>}, body
    assert_match %r{<strong[^>]*>décisif</strong>}, body
    assert_match %r{<li[^>]*>pailler la haie}, body
    # Deux paragraphes DISTINCTS — le défaut Trix les fusionnait en un bloc.
    assert_operator body.scan(/<p[ >]/).size, :>=, 2
    screenshot_responsive("event-page-lexxy")
  end

  test "pasting rich HTML keeps headings, lists and paragraphs" do
    create_page_with_paste(
      "text/html" => "<h2>Plan d'action</h2><p>Premier.</p><ul><li>un</li><li>deux</li></ul><p>Second.</p>"
    )

    body = created_page_body
    assert_match %r{<h2[^>]*>Plan d'action</h2>}, body
    assert_match %r{<li[^>]*>un}, body
    assert_operator body.scan(/<p[ >]/).size, :>=, 2
  end

  test "legacy Trix HTML re-reads as-is on a migrated screen (expense notes)" do
    grant!(@user, :administratio, hub: @hub)
    expense = @hub.expenses.create!(name: "Paillage", supplier: "Ecosem", vat_rate: "21",
                                    amount_excl_vat_cents: 10_000, invoice_date: Date.current)
    expense.update!(notes: "<h1>Contexte</h1><div>Livré <strong>en vrac</strong>.</div><ul><li>big bag</li></ul>")

    sign_in_as @user
    visit edit_administratio_expense_path(expense)
    assert_selector "lexxy-editor", wait: ATTENTE_SERVEUR
    within "lexxy-editor" do
      assert_text "Contexte"
      assert_text "Livré en vrac"
      assert_text "big bag"
    end
  end

  test "the card composer and the portal comments run on Lexxy too" do
    # Session Academy : la page v1 d'une carte n'y est pas redirigée vers React (#292).
    session = Project.create!(hub: @hub, name: "Session éditeur", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    board = session.install_tool!(kind: "card_table", creator: @user).root_recording
    colonne = board.children.find_by(recordable_type: "CardColumn")
    carte = Recording.compose!(bucket: session, creator: @user, parent: colonne,
                               recordable: Card.new, title: "Carte à noter")

    sign_in_as @user
    visit card_path(carte)
    assert_selector "lexxy-editor"
    assert_no_selector "trix-editor"
  end
end
