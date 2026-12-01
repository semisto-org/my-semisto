require "test_helper"

# #871 — la frontière des « nouveaux messages » d'une conversation de ping.
#
# Le piège central est un ORDRE : `mark_read_for` écrase `last_read_at`. Si le
# seuil est lu après l'ouverture, il vaut « maintenant » et le trait ne peut
# plus JAMAIS s'afficher. Le test qui compte est donc celui qui OUVRE la
# conversation — donc déclenche le marquage — et exige le trait sur ce
# même affichage.
class PingUnreadDividerTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @moi.update!(full_name: "Michael Brasseur")
    @autre.update!(full_name: "Mohammad Weberling")
    sign_in_as @moi
    post switch_hub_path(@hub)
    @conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
  end

  # Le décor explicite demandé par la stratégie de test : deux messages
  # antérieurs au seuil, deux postérieurs.
  def decor(seuil: 1.hour.ago)
    @anciens = [ poste(@autre, "Salut, tu as vu le devis ?", 3.hours.ago),
                 poste(@moi, "Oui, je regarde ça", 2.hours.ago) ]
    lire!(seuil)
    @nouveaux = [ poste(@autre, "Le pépiniériste rappelle demain", 30.minutes.ago),
                  poste(@autre, "Et il faut trancher pour les greffons", 10.minutes.ago) ]
  end

  def poste(auteur, corps, quand)
    m = @conv.ping_messages.create!(creator: auteur, body: corps)
    m.update_column(:created_at, quand)
    m
  end

  def lire!(quand) = @conv.ping_participants.where(user: @moi).update_all(last_read_at: quand)

  # Le trait tombe-t-il entre le bon message et le précédent ? On mesure des
  # POSITIONS, pas une présence : « il existe quelque part » ne prouve rien.
  def positions(corps_ancien, corps_nouveau)
    b = response.body
    [ b.index(corps_ancien), b.index("ping-unread-divider"), b.index(corps_nouveau) ]
  end

  # ── Le piège : ouvrir MARQUE, et le trait doit tout de même paraître ────────

  test "le panneau de la sidebar rend le trait SUR L'AFFICHAGE QUI MARQUE LA LECTURE" do
    decor
    assert_not_nil @conv.last_read_at_for(@moi)

    get quick_reply_ping_path(@conv)
    assert_response :success
    assert_select "[data-testid=ping-unread-divider]", 1

    # …et l'ouverture a bien marqué la conversation lue (le comportement
    # d'origine n'est pas sacrifié pour obtenir le trait).
    assert_not @conv.reload.unread_for?(@moi)
  end

  test "la page pleine rend le trait sur l'affichage qui marque la lecture" do
    decor
    get ping_path(@conv)
    assert_response :success
    assert_select "[data-testid=ping-unread-divider]", 1
    assert_not @conv.reload.unread_for?(@moi)
  end

  # ── La PLACE du trait, pas seulement son existence ──────────────────────────

  test "dans le panneau, le trait tombe exactement avant le premier message non lu" do
    decor
    get quick_reply_ping_path(@conv)
    avant, trait, apres = positions("Oui, je regarde ça", "Le pépiniériste rappelle demain")
    assert avant && trait && apres, "les trois repères doivent être rendus"
    assert_operator avant, :<, trait
    assert_operator trait, :<, apres
  end

  test "en page pleine, le fil est inversé : le trait se rend APRÈS son message" do
    decor
    get ping_path(@conv)
    b = response.body
    # `column-reverse` : l'ordre du DOM est décroissant, donc « au-dessus de X à
    # l'écran » s'écrit « après X dans le DOM ». Le trait doit donc se trouver
    # entre le premier message non lu (plus bas dans le DOM) et le dernier lu.
    assert_operator b.index("Le pépiniériste rappelle demain"), :<, b.index("ping-unread-divider")
    assert_operator b.index("ping-unread-divider"), :<, b.index("Oui, je regarde ça")
  end

  # ── Les cas où le trait ne doit PAS paraître ────────────────────────────────

  test "aucun trait quand rien n'est arrivé depuis la dernière lecture" do
    poste(@autre, "Salut", 3.hours.ago)
    poste(@moi, "Salut à toi", 2.hours.ago)
    lire!(1.hour.ago)

    get quick_reply_ping_path(@conv)
    assert_select "[data-testid=ping-unread-divider]", 0
    get ping_path(@conv)
    assert_select "[data-testid=ping-unread-divider]", 0
  end

  test "mes propres messages ne me sont pas « nouveaux »" do
    poste(@autre, "Tu peux relire ?", 3.hours.ago)
    lire!(2.hours.ago)
    poste(@moi, "Relu de mon côté", 1.hour.ago) # postérieur au seuil, mais de moi

    get quick_reply_ping_path(@conv)
    assert_select "[data-testid=ping-unread-divider]", 0
    get ping_path(@conv)
    assert_select "[data-testid=ping-unread-divider]", 0
  end

  test "mon message n'attire pas le trait, mais celui d'après si" do
    poste(@autre, "Tu peux relire ?", 4.hours.ago)
    lire!(3.hours.ago)
    poste(@moi, "Relu de mon côté", 2.hours.ago)
    poste(@autre, "Parfait, je signe", 1.hour.ago)

    get quick_reply_ping_path(@conv)
    avant, trait, apres = positions("Relu de mon côté", "Parfait, je signe")
    assert_operator avant, :<, trait
    assert_operator trait, :<, apres
  end

  test "aucun trait quand TOUT est nouveau — il ne séparerait rien" do
    # Conversation jamais ouverte : `last_read_at` est nul.
    poste(@autre, "Premier message", 2.hours.ago)
    poste(@autre, "Deuxième message", 1.hour.ago)
    assert_nil @conv.last_read_at_for(@moi)

    get quick_reply_ping_path(@conv)
    assert_select "[data-testid=ping-unread-divider]", 0
  end

  test "aucun trait quand le premier message affiché est déjà le premier non lu" do
    lire!(3.hours.ago)
    poste(@autre, "Tout est neuf", 1.hour.ago)

    get quick_reply_ping_path(@conv)
    assert_select "[data-testid=ping-unread-divider]", 0
  end

  # ── Stabilité : rouvrir ne rejoue pas le trait ──────────────────────────────

  test "une fois lue, rouvrir la conversation ne remontre pas le trait" do
    decor
    get quick_reply_ping_path(@conv)
    assert_select "[data-testid=ping-unread-divider]", 1

    get quick_reply_ping_path(@conv)
    assert_select "[data-testid=ping-unread-divider]", 0,
                  "le trait a fait son travail : il ne se rejoue pas à chaque ouverture"
  end

  test "le libellé est celui du design, en français" do
    decor
    get quick_reply_ping_path(@conv)
    assert_select "[data-testid=ping-unread-divider]", text: /Nouveaux messages/
    assert_no_match(/New messages/i, response.body)
  end

  # ── Le temps réel ne déplace pas le trait ──────────────────────────────────

  test "un message qui arrive en temps réel ne déplace pas le trait" do
    decor
    get quick_reply_ping_path(@conv)
    trait_avant = response.body.index("ping-unread-divider")

    # La diffusion temps réel ne rend QUE le message (`ping_messages/compact`
    # / `ping_messages/message`) : rien dans ces partiels ne connaît le trait,
    # donc il ne peut pas bouger sous les yeux du lecteur.
    diffusion = ActionCable.server.pubsub
    assert diffusion, "le transport existe"
    partiels = %w[app/views/ping_messages/_compact.html.erb app/views/ping_messages/_message.html.erb]
    partiels.each do |chemin|
      assert_no_match(/unread_divider|unread_boundary/, File.read(Rails.root.join(chemin)),
                      "#{chemin} ne doit rien savoir du trait")
    end
    assert_not_nil trait_avant
  end
end
