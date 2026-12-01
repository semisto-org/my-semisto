require "application_system_test_case"

# Glisser-déposer des fichiers dans la Messagerie (comme sur Slack) : lâchés sur
# un salon ou un ping, les fichiers rejoignent l'aperçu du composer et partent
# à l'envoi — plusieurs d'un coup.
class ChatDropTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @ami = User.create!(email_address: "ami-drop@terranova.test", password: "password-ami-1234", full_name: "Ami Dupont")
    Membership.create!(user: @ami, hub: @hub, role: "member")

    @projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    outil = @projet.tools.find_by(kind: "campfire") || @projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @ami ])
  end

  test "dans un salon, deux fichiers lâchés sur le fil attendent dans le composer puis partent" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "[data-testid=chat-room]", wait: ATTENTE_SERVEUR

    survoler_de_fichiers "[data-testid=chat-room] #campfire_lines"
    assert_selector "[data-testid=chat-drop-overlay]:not([hidden])"
    screenshot_responsive("chat-depot-voile")

    lacher_des_fichiers "[data-testid=chat-room] #campfire_lines", [ "notes.txt", "budget.txt" ]
    assert_no_selector "[data-testid=chat-drop-overlay]:not([hidden])"
    assert_selector "[data-testid=chat-attachment-previews] [data-testid=attachment-preview]", count: 2
    assert_selector "[data-testid=chat-send]:not([disabled])"
    screenshot_responsive("chat-depot-apercu")

    assert_difference -> { CampfireLine.count }, 2 do
      find("[data-testid=chat-send]").click
      assert_no_selector "[data-testid=attachment-preview]", wait: ATTENTE_SERVEUR
    end
    noms = @salon.recordable.lines.order(:created_at, :id).last(2).map { |l| l.attachment.filename.to_s }
    assert_equal [ "notes.txt", "budget.txt" ], noms
  end

  test "dans un ping, un fichier lâché sur le champ rejoint celui déjà choisi" do
    sign_in_as @user
    visit messagerie_ping_path(@conversation)
    assert_selector "[data-testid=ping-room]", wait: ATTENTE_SERVEUR

    lacher_des_fichiers "[data-testid=ping-composer-field]", [ "un.txt" ]
    lacher_des_fichiers "[data-testid=ping-room] #ping_messages", [ "deux.txt" ]
    assert_selector "[data-testid=ping-attachment-previews] [data-testid=attachment-preview]", count: 2

    assert_difference -> { PingMessage.count }, 1 do
      find("[data-testid=ping-send]").click
      assert_no_selector "[data-testid=attachment-preview]", wait: ATTENTE_SERVEUR
    end
    assert_equal %w[un.txt deux.txt], PingMessage.order(:created_at).last.files.map { |f| f.filename.to_s }
  end

  private
    def survoler_de_fichiers(selecteur)
      page.execute_script(<<~JS, selecteur)
        const cible = document.querySelector(arguments[0])
        const dt = new DataTransfer()
        dt.items.add(new File(["x"], "x.txt", { type: "text/plain" }))
        cible.dispatchEvent(new DragEvent("dragenter", { bubbles: true, cancelable: true, dataTransfer: dt }))
        cible.dispatchEvent(new DragEvent("dragover", { bubbles: true, cancelable: true, dataTransfer: dt }))
      JS
    end

    def lacher_des_fichiers(selecteur, noms)
      page.execute_script(<<~JS, selecteur, noms)
        const cible = document.querySelector(arguments[0])
        const dt = new DataTransfer()
        arguments[1].forEach((nom) => {
          dt.items.add(new File(["contenu de " + nom], nom, { type: "text/plain" }))
        })
        cible.dispatchEvent(new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer: dt }))
      JS
    end
end
