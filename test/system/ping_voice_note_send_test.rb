require "application_system_test_case"

# Michael, 2026-10-05, sur /messaging/pings/7 : « Envoyer un message vocal ne
# fonctionne pas. Ça enregistre, puis quand je fais "Envoyer", rien ne part. »
#
# La cause : le micro pose la note dans son champ caché par le code
# (`input.files = …`), ce qui ne déclenche aucun `change`. Le composer de chat
# (`chat_composer#refreshSend`) ne comptait d'ailleurs que le trombone comme
# pièce jointe. Le composer restait donc « vide » à ses yeux, et « Envoyer »
# désactivé.
#
# Le navigateur de test n'a pas de micro : on remplace `getUserMedia` et
# `MediaRecorder` par des doublures qui rendent un vrai blob webm. Tout le reste
# (contrôleurs Stimulus, formulaire, serveur) est le vrai chemin.
class PingVoiceNoteSendTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @autre = users(:two)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @autre ])
    sign_in_as @user
  end

  def micro_simule!
    webm = Base64.strict_encode64(file_fixture("voice-note.webm").binread)
    page.execute_script(<<~JS)
      const octets = Uint8Array.from(atob("#{webm}"), (c) => c.charCodeAt(0))
      navigator.mediaDevices.getUserMedia = async () => ({ getTracks: () => [] })
      window.MediaRecorder = class extends EventTarget {
        constructor() { super(); this.state = "inactive"; this.mimeType = "audio/webm" }
        start() { this.state = "recording" }
        stop() {
          this.state = "inactive"
          const data = new Blob([octets], { type: "audio/webm" })
          this.dispatchEvent(Object.assign(new Event("dataavailable"), { data }))
          this.dispatchEvent(new Event("stop"))
        }
      }
    JS
  end

  test "une note vocale seule active « Envoyer » et part" do
    visit messagerie_ping_path(@conversation)
    editeur_pret!("[data-testid=ping-composer-field]")
    assert has_selector?("[data-testid=ping-send][disabled]", wait: ATTENTE_SERVEUR)

    micro_simule!
    js_click "[data-testid=voice-record-button]"
    assert_selector "[data-testid=voice-cancel-button]", visible: true
    js_click "[data-testid=voice-record-button]"

    assert_selector "[data-testid=ping-send]:not([disabled])", wait: ATTENTE_SERVEUR
    js_click "[data-testid=ping-send]"

    assert_selector "[data-testid=ping-message] audio", wait: ATTENTE_SERVEUR
    assert @conversation.ping_messages.reload.last.voice_note.attached?
  end

  test "retirer la note vocale rend « Envoyer » inerte à nouveau" do
    visit messagerie_ping_path(@conversation)
    editeur_pret!("[data-testid=ping-composer-field]")

    micro_simule!
    js_click "[data-testid=voice-record-button]"
    assert_selector "[data-testid=voice-cancel-button]", visible: true
    js_click "[data-testid=voice-record-button]"
    assert_selector "[data-testid=ping-send]:not([disabled])", wait: ATTENTE_SERVEUR

    js_click "[data-testid=voice-discard-button]"
    assert_selector "[data-testid=ping-send][disabled]", wait: ATTENTE_SERVEUR
  end
end
