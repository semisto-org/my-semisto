require "test_helper"

# #870 — Michael, 2026-08-24 : « je n'avais pas vu le lien "Retirer" et j'avais
# cliqué sur la croix, qui ferme la sidebar. »
#
# Il ne l'avait pas vu PARCE QU'IL N'EXISTAIT PAS : `discard` reste `hidden`
# jusqu'à `finalize()`, donc jusqu'à l'ARRÊT de l'enregistrement. Pendant qu'on
# enregistre, la seule croix de l'écran est celle qui ferme la sidebar. Le geste
# le plus destructeur était le seul visible.
#
# Un défaut d'affordance ne se prouve pas au navigateur sans micro — MediaRecorder
# n'existe pas dans un Chrome headless sans périphérique. On garde donc le
# CONTRAT DE L'ÉCRAN : le bouton d'abandon existe dans le DOM, il se lit comme un
# bouton, il porte le geste `voice-recorder#cancel`, et l'avertissement de
# fermeture est là pour être posé.
class VoiceRecorderAffordanceTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @autre = users(:two)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @autre ])
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "le geste d'abandon EXISTE, et il se lit comme un bouton" do
    get messagerie_ping_path(@conversation)
    assert_response :success

    annuler = css_select("[data-testid=voice-cancel-button]").first
    assert annuler, "sans ce bouton, la seule croix de l'écran ferme la sidebar"
    assert_equal "button", annuler["type"]
    assert_includes annuler["data-action"].to_s, "voice-recorder#cancel"
    assert_equal I18n.t("ui.voice_cancel"), annuler.text.strip

    # Il se lit comme un bouton, pas comme une mention légale : bordure, fond au
    # survol, graisse. L'oracle est la FORME, pas une teinte précise.
    classes = annuler["class"].to_s
    assert_includes classes, "border", "un bouton a un contour"
    assert_includes classes, "font-semibold", "un geste destructeur n'est pas en texte auxiliaire"
  end

  test "aucune seconde croix ne vient concurrencer celle de la sidebar" do
    get messagerie_ping_path(@conversation)
    # Deux ✕ de sens différent à proximité, c'est le défaut d'origine.
    annuler = css_select("[data-testid=voice-cancel-button]").first
    refute_includes annuler.text, "✕"
    refute_includes annuler.text, "×"
  end

  test "« Retirer » n'est plus un lien gris de la taille d'une mention légale" do
    get messagerie_ping_path(@conversation)
    retirer = css_select("[data-testid=voice-discard-button]").first
    assert retirer, "le geste d'après-arrêt doit rester"
    classes = retirer["class"].to_s
    assert_includes classes, "border"
    assert_includes classes, "font-semibold"
    refute_includes classes, "hover:underline", "ce n'est plus un lien"
  end

  test "la sidebar porte de quoi PRÉVENIR avant de fermer sur un enregistrement" do
    get root_path
    aside = css_select("[data-testid=notifications-sidebar]").first
    assert aside, "la sidebar doit être rendue"
    assert_equal I18n.t("ui.voice_recording_warning"), aside["data-voice-recording-warning"],
      "sans ce message, un enregistrement en cours disparaît SANS UN MOT"
  end

  test "le composer PLEIN ÉCRAN reçoit la même amélioration" do
    # Même partial : la garde vaut de vérifier que la surface le rend bien.
    get messagerie_ping_path(@conversation)
    assert_select "[data-testid=voice-cancel-button]", 1
    assert_select "[data-testid=voice-discard-button]", 1
  end
end
