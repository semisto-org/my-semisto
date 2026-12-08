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

  test "la page pleine rend le trait sur l'affichage qui marque la lecture" do
    decor
    get messagerie_ping_path(@conv)
    assert_response :success
    assert_select "[data-testid=ping-unread-divider]", 1
    assert_not @conv.reload.unread_for?(@moi)
  end

  # ── La PLACE du trait, pas seulement son existence ──────────────────────────

  test "en page pleine, le fil est inversé : le trait se rend APRÈS son message" do
    decor
    get messagerie_ping_path(@conv)
    b = response.body
    # `column-reverse` : l'ordre du DOM est décroissant, donc « au-dessus de X à
    # l'écran » s'écrit « après X dans le DOM ». Le trait doit donc se trouver
    # entre le premier message non lu (plus bas dans le DOM) et le dernier lu.
    assert_operator b.index("Le pépiniériste rappelle demain"), :<, b.index("ping-unread-divider")
    assert_operator b.index("ping-unread-divider"), :<, b.index("Oui, je regarde ça")
  end

  # ── Les cas où le trait ne doit PAS paraître ────────────────────────────────

  # ── Stabilité : rouvrir ne rejoue pas le trait ──────────────────────────────

  # ── Le temps réel ne déplace pas le trait ──────────────────────────────────

end
