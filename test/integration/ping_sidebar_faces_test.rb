require "test_helper"

# #869 (A) — le VISAGE d'une conversation dans la liste des pings. Depuis le
# 2026-10-05 cette liste vit dans la Messagerie (« Messages directs ») et non
# plus dans la rangée de jetons de la barre latérale : le partial du visage est
# le même, la règle aussi.
#
# Le défaut constaté en prod le 2026-08-24 : quatre jetons sur cinq portaient
# l'avatar de Nova. La cause était `vedette = autres.first` — élire un
# participant au hasard pour représenter une conversation à plusieurs. Nova étant
# membre de toutes les conversations de projet, elle sortait en tête.
#
# Le cas de test est donc construit sur le cas RÉEL : un groupe qui contient
# Nova ET au moins deux humains. Un groupe sans Nova passerait sans rien prouver.
class PingSidebarFacesTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @coequipiere = users(:two)
    @hub = hubs(:wallonie)
    @moi.update!(full_name: "Michael Brasseur")
    @coequipiere.update!(full_name: "Maïlys Vanloo")
    @tiers = User.create!(email_address: "mohammad-869@terranova.test", full_name: "Mohammad Weberling",
                          kind: "human", password: "password")
    Membership.find_or_create_by!(user: @tiers, hub: @hub) { |m| m.role = "member" }
    @nova = User.nova
    Membership.find_or_create_by!(user: @nova, hub: @hub) { |m| m.role = "member" }

    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def jeton = css_select("[data-testid=messagerie-direct]").first.to_s

  def groupe_avec_nova(nom: "Coordination Academy")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @coequipiere, @tiers, @nova ])
    conv.update!(name: nom)
    conv
  end

  test "un groupe qui contient Nova ne porte JAMAIS le visage de Nova" do
    groupe_avec_nova
    get messagerie_path
    assert_response :success

    assert_select "[data-testid=messagerie-direct] [data-testid=ping-face-stack]", 1,
                  "un groupe montre des avatars empilés, pas un visage élu"
    assert_no_match(/title="Nova"/, jeton, "Nova n'est jamais le visage d'un groupe")
    # Et ce sont bien des humains de la conversation qui sont montrés.
    assert_match(/title="Maïlys"|title="Mohammad"/, jeton) # #1063 — prénom
  end

  test "le libellé sous le jeton reste le titre pour un groupe" do
    groupe_avec_nova(nom: "Design Labs")
    get messagerie_path
    assert_match "Design Labs", jeton
  end

  test "une conversation à deux garde l'avatar et le nom de l'autre personne" do
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @tiers ])
    get messagerie_path

    assert_select "[data-testid=messagerie-direct] [data-testid=ping-face-stack]", 0
    assert_match(/title="Mohammad"/, jeton)
    assert_match "Mohammad", jeton, "le libellé reste le nom de la personne" # #1063 — prénom
  end

  test "un tête-à-tête AVEC Nova reste représenté par Nova — c'est la personne en face" do
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @nova ])
    get messagerie_path
    assert_response :success
    assert_match(/title="Nova"/, jeton)
  end

  test "un groupe dont Nova est le seul autre participant n'a pas de jeton vide" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @nova ])
    conv.update!(name: "Notes avec Nova") # `name` présent ⇒ groupe

    get messagerie_path
    assert_response :success
    assert_select "[data-testid=messagerie-direct] [data-testid=ping-face-stack]", 1
    # Repli sur notre propre visage plutôt qu'un rond vide.
    assert_match(/title="Michael"/, jeton)
  end

  test "une image de groupe l'emporte sur tout visage" do
    conv = groupe_avec_nova(nom: "Coordination Pépinière-école")
    conv.cover.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
                      filename: "cover.png", content_type: "image/png")

    get messagerie_path
    assert_select "[data-testid=messagerie-direct] [data-testid=ping-face-cover]", 1
    assert_select "[data-testid=messagerie-direct] [data-testid=ping-face-stack]", 0
  end

  # ── #869 (B) — la bande de participants du panneau ouvert ──────────────────

  test "le panneau ouvert montre les participants HUMAINS entre l'en-tête et le fil" do
    conv = groupe_avec_nova
    get quick_reply_ping_path(conv)
    assert_response :success

    assert_select "[data-testid=sidebar-chat-participants]", 1
    assert_select "[data-testid=sidebar-chat-participant]", 3, "trois humains, Nova exclue"
    assert_select "[data-testid=sidebar-chat-participants][data-participant-id=?]", @nova.id.to_s, 0

    # La bande vient AVANT le fil : c'est ce que demande le retour de Michael.
    corps = response.body
    assert_operator corps.index("sidebar-chat-participants"), :<, corps.index("sidebar-chat-lines")
    # Et APRÈS l'en-tête (le bouton retour en est le premier élément).
    assert_operator corps.index("sidebar-chat-back"), :<, corps.index("sidebar-chat-participants")
  end

  test "le fil du panneau est blanc, distinct du fond de la sidebar" do
    conv = groupe_avec_nova
    get quick_reply_ping_path(conv)
    classes = css_select("[data-testid=sidebar-chat-lines]").first["class"].to_s
    assert_includes classes, "bg-white"
  end

  test "l'en-tête du panneau n'élit pas non plus un participant au hasard" do
    conv = groupe_avec_nova
    get quick_reply_ping_path(conv)
    entete = css_select("header").first.to_s
    assert_no_match(/title="Nova"/, entete)
    assert_match(/data-testid="ping-face-stack"/, entete)
  end
end
