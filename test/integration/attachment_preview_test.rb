require "test_helper"

# ISC-595 — l'aperçu avant envoi (parité basecamp.com/5, « Preview images
# before uploading in chat and pings »). Choisir un fichier dans le composer du
# chat ou d'un ping ne poste plus rien : une miniature attend dans le composer,
# le ✕ retire le fichier, et rien ne part avant la soumission.
#
# L'aperçu lui-même est du JS (URL.createObjectURL) qu'un test d'intégration ne
# rend pas ; ce que ces tests ÉPINGLENT, c'est le câblage qui rend le geste
# possible — et surtout l'absence du câblage qui rendait le geste impossible :
# le `onchange → requestSubmit()` du chat, qui postait le fichier à la seconde
# où on le choisissait.
class AttachmentPreviewTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @two = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "le composer du chat n'envoie plus au choix du fichier : il montre" do
    projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    projet.project_memberships.create!(user: @user)
    recording = projet.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording

    get campfire_path(recording)
    assert_response :success

    input = css_select("input[name='campfire_line[attachments][]']").first
    assert input, "le champ fichier du composer doit exister"
    assert input["multiple"], "plusieurs fichiers d'un coup (trombone ou glisser-déposer)"
    assert_nil input["onchange"], "l'envoi immédiat au choix du fichier doit avoir disparu : choisir ≠ poster"
    assert_equal "input", input["data-attachment-preview-target"]
    assert_includes input["data-action"].to_s, "change->attachment-preview#update"

    form = css_select("form[action='#{campfire_campfire_lines_path(recording)}']").first
    assert_includes form["data-controller"].to_s, "attachment-preview"
    assert_includes form["data-action"].to_s, "turbo:submit-end->attachment-preview#reset",
      "après un envoi réussi, les tuiles d'aperçu doivent se vider"
    assert form["data-attachment-preview-remove-label-value"].present?,
      "le libellé du ✕ vient de l'i18n, pas du JS"

    # La rangée d'aperçu vit DANS le composer et se tait tant qu'elle est vide.
    apercus = css_select("[data-testid=chat-attachment-previews]").first
    assert apercus, "la zone d'aperçu doit exister dans le composer"
    assert_includes apercus["class"].to_s, "empty:hidden",
      "vide, la rangée ne doit occuper aucun espace"
  end

  test "le composer d'un ping porte l'aperçu, et le libellé ne recopie plus le nom" do
    post pings_path(user_id: @two.id)
    conversation = PingConversation.order(:created_at).last

    get ping_path(conversation)
    assert_response :success

    input = css_select("input[name='ping_message[files][]']").first
    assert input, "le champ fichiers du composer doit exister"
    assert_equal "input", input["data-attachment-preview-target"]
    assert_includes input["data-action"].to_s, "change->attachment-preview#update"
    assert_select "[data-testid=ping-attachment-previews]", 1

    # Le recopiage du nom dans le libellé (file-button) a cédé la place aux
    # tuiles — sur un 1:1, plus aucun file-button à l'écran.
    assert_select "[data-controller~=file-button]", 0
  end

  test "la réponse rapide de la sidebar porte le même aperçu que la page" do
    post pings_path(user_id: @two.id)
    conversation = PingConversation.order(:created_at).last

    get quick_reply_ping_path(conversation)
    assert_response :success

    input = css_select("input[name='ping_message[files][]']").first
    assert input, "le champ fichiers de la réponse rapide doit exister"
    assert_equal "input", input["data-attachment-preview-target"]
    assert_includes input["data-action"].to_s, "change->attachment-preview#update"
    assert_select "[data-testid=quick-reply-attachment-previews]", 1
    assert_select "[data-controller~=file-button]", 0
  end

  # Le geste complet côté serveur : une image SEULE, prévisualisée puis envoyée
  # sans un mot de texte, doit devenir un message — c'est le flux nominal de la
  # feature (« on voit ce qu'on va poster, puis on envoie »).
  test "un ping d'image seule, sans texte, part et s'attache" do
    post pings_path(user_id: @two.id)
    conversation = PingConversation.order(:created_at).last
    image = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/avatar.png"), "image/png")

    assert_difference -> { PingMessage.count }, 1 do
      post ping_ping_messages_path(conversation), params: { ping_message: { body: "", files: [ image ] } }
    end
    message = PingMessage.order(:created_at).last
    assert message.files.attached?, "le fichier prévisualisé doit être attaché au message"
    assert_equal 1, message.files.count
  end
end
