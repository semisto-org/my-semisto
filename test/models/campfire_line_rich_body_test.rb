require "test_helper"

# Le corps riche d'une ligne de chat — #597.
#
# Michael a demandé « le même éditeur Trix que sur Basecamp ». Relevé du DOM de
# leur salon le 2026-08-03 : ce n'est PAS Trix, c'est **Lexxy**
# (`lexxy-editor`, `lexxy-toolbar`, `lexxy-heading-dropdown`…), l'éditeur que
# 37signals a écrit pour Rails et qui succède à Trix.
#
# Ce que ce fichier défend n'est pas l'éditeur mais le STOCKAGE, qui est le vrai
# point dur : `campfire_lines.body` est une colonne texte simple, lue par Nova,
# par la recherche, par l'API et par les chatbots. Le riche se pose À CÔTÉ
# (`has_rich_text :rich_body`, table polymorphe d'ActionText) ; aucune migration
# ne touche `campfire_lines`, et AUCUNE ligne déjà écrite ne bouge.
class CampfireLineRichBodyTest < ActiveSupport::TestCase
  include ActionCable::TestHelper
  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @recording = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    @campfire = @recording.recordable
  end

  # ── La validation : quatre voies, aucune obligatoire seule ──────────────────

  test "une ligne au seul corps riche est valide" do
    ligne = @campfire.lines.new(creator: @user, rich_body: "<p>Rendez-vous <strong>vendredi</strong></p>")

    assert ligne.valid?, ligne.errors.full_messages.to_sentence
  end

  test "une ligne au seul corps texte reste valide" do
    ligne = @campfire.lines.new(creator: @user, body: "Rendez-vous vendredi")

    assert ligne.valid?, "c'est la voie des chatbots (jeton API) et de toutes les lignes déjà écrites"
  end

  test "une ligne à la seule note vocale est valide" do
    ligne = @campfire.lines.new(creator: @user)
    ligne.voice_note.attach(io: File.open(Rails.root.join("test/fixtures/files/voice-note.webm")),
                            filename: "voice-note.webm", content_type: "audio/webm")

    assert ligne.valid?, ligne.errors.full_messages.to_sentence
  end

  test "une ligne à la seule pièce jointe est valide" do
    ligne = @campfire.lines.new(creator: @user)
    ligne.attachment.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
                            filename: "avatar.png", content_type: "image/png")

    assert ligne.valid?, "poster une photo seule est un geste du composer"
  end

  test "une ligne sans rien est invalide" do
    ligne = @campfire.lines.new(creator: @user)

    assert_not ligne.valid?
    assert ligne.errors.key?(:body)
  end

  # Un éditeur riche qu'on vient de vider ne rend pas une chaîne vide : Lexxy
  # rend `<p><br></p>`. Sans normalisation, le bouton « Envoyer » d'un champ vide
  # créerait une bulle sans texte — et `rich_body?` mentirait à tout le reste.
  test "un corps riche vide ne compte pas comme du contenu" do
    ligne = @campfire.lines.new(creator: @user, rich_body: "<p><br></p>")

    assert_not ligne.valid?, "un éditeur vidé rend <p><br></p>, pas une chaîne vide"
    assert_not ligne.rich_body?
  end

  # Et il ne laisse RIEN en base. Le trombone et le micro envoient le formulaire
  # tel quel, éditeur vide compris : sans normalisation, chaque photo et chaque
  # note vocale écrirait au passage une ligne d'ActionText vide. Mesuré : 1 ligne
  # de trop par envoi.
  test "un corps riche vide ne laisse aucune ligne ActionText en base" do
    ligne = @campfire.lines.create!(creator: @user, body: "une photo", rich_body: "<p><br></p>")

    assert_equal 0, ActionText::RichText.where(record: ligne).count,
      "un éditeur vide ne doit rien écrire dans action_text_rich_texts"
  end

  # ── Le miroir : ce qui garde les lecteurs de `body` en état de marche ───────

  test "le corps riche se miroite en texte dans body" do
    ligne = @campfire.lines.create!(creator: @user, rich_body: "<p>Rendez-vous <strong>vendredi</strong></p>")

    assert_equal "Rendez-vous vendredi", ligne.reload.body,
      "Nova, la recherche et l'API lisent `body` : sans miroir, elles ne verraient plus rien"
  end

  # LE garde-fou du miroir. Une ligne ancienne n'a pas de corps riche ; si le
  # miroir écrivait quand même, la moindre mise à jour (un boost, une pièce
  # jointe ajoutée) remplacerait son texte par la chaîne vide.
  test "mettre à jour une ligne ancienne n'efface pas son corps texte" do
    ligne = @campfire.lines.create!(creator: @user, body: "Écrit avant l'éditeur riche")

    ligne.update!(updated_at: 1.minute.from_now)

    assert_equal "Écrit avant l'éditeur riche", ligne.reload.body
    assert_not ligne.rich_body?, "aucun corps riche ne doit apparaître de nulle part"
  end

  # Le rendu préfère TOUJOURS le riche ; le miroir est une lecture de secours.
  # S'il devenait la source, un message écrit en gras s'afficherait aplati.
  test "le corps riche survit au miroir" do
    ligne = @campfire.lines.create!(creator: @user, rich_body: "<p>Rendez-vous <strong>vendredi</strong></p>")

    assert ligne.reload.rich_body?
    assert_includes ligne.rich_body.body.to_html, "<strong>"
  end

  # ── Nova, réveillée depuis une ligne riche ─────────────────────────────────

  test "@nova dans une ligne riche réveille Nova" do
    assert_enqueued_with(job: NovaReplyJob) do
      @campfire.lines.create!(creator: @user, rich_body: "<p>@nova peux-tu résumer&nbsp;?</p>")
    end
  end

  test "@nova dans une ligne texte réveille toujours Nova" do
    assert_enqueued_with(job: NovaReplyJob) do
      @campfire.lines.create!(creator: @user, body: "@nova peux-tu résumer ?")
    end
  end

  # ── La diffusion temps réel ────────────────────────────────────────────────
  #
  # C'EST le piège connu du passage à ActionText : le partiel se rend hors
  # requête, en contexte de job, sans local `campfire` et avec `Current.user`
  # nul. Un rendu riche qui marche dans la page et casse dans le stream ne se
  # voit qu'à l'usage, une fois déployé.
  test "une ligne riche est diffusée, et son HTML riche arrive dans le stream" do
    ligne = nil

    assert_broadcasts(@campfire.to_gid_param, 1) do
      ligne = @campfire.lines.create!(creator: @user, rich_body: "<p>Voilà la <em>parcelle</em></p>")
    end

    diffuse = dernier_stream
    assert_includes diffuse, "campfire_line_#{ligne.id}"
    assert_includes diffuse, "<em>parcelle</em>",
      "le rendu ActionText hors requête est le piège : il casse sans rien dire dans la page"
    assert_includes diffuse, "tn-chat-rich"
  end

  # La contrepartie : une ligne ANCIENNE diffusée passe toujours par `chat_body`.
  test "une ligne texte diffusée garde son rendu legacy" do
    assert_broadcasts(@campfire.to_gid_param, 1) do
      @campfire.lines.create!(creator: @user, body: "avant **vendredi**")
    end

    diffuse = dernier_stream
    assert_includes diffuse, "<strong>vendredi</strong>"
    assert_not_includes diffuse, "tn-chat-rich"
  end

  private

  # Le canal stocke ses messages ENCODÉS en JSON : chercher « <em> » dans la
  # charge brute ne trouve rien, on n'y lit que des « \u003cem\u003e ». Un test
  # qui compare la mauvaise forme passe au vert ou au rouge pour de mauvaises
  # raisons ; on décode avant d'assener.
  def dernier_stream = ActiveSupport::JSON.decode(broadcasts(@campfire.to_gid_param).last)
end
