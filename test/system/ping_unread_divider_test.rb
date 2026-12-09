require "application_system_test_case"

# #871 — le trait « Nouveaux messages », vu au navigateur, sur les DEUX surfaces
# (la Messagerie et la page pleine)
# et dans les DEUX états (avec et sans nouveaux messages). Sert aussi à produire
# les quatre captures jointes à la PR.
class PingUnreadDividerSystemTest < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @hub = @moi.memberships.order(:created_at, :id).first.hub
    @moi.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")
    @moi.update!(full_name: "Michael Brasseur")

    @autre = User.create!(email_address: "mohammad-871@terranova.test",
                          password: "password-871-1234", full_name: "Mohammad Weberling")
    Membership.create!(user: @autre, hub: @hub, role: "member")
    @conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])

    poste(@autre, "Salut, tu as vu le devis du pépiniériste ?", 3.hours.ago)
    poste(@moi, "Oui, je regarde ça cet après-midi", 2.hours.ago)
    poste(@autre, "Il rappelle demain matin", 30.minutes.ago)
    poste(@autre, "Et il faut trancher pour les greffons", 10.minutes.ago)
  end

  def poste(auteur, corps, quand)
    m = @conv.ping_messages.create!(creator: auteur, body: corps)
    m.update_column(:created_at, quand)
    m
  end

  # Repose le seuil de lecture entre deux captures : ouvrir MARQUE la
  # conversation lue, donc sans cette remise à zéro la seconde capture serait
  # forcément « sans nouveaux messages ».
  def seuil!(quand) = @conv.ping_participants.where(user: @moi).update_all(last_read_at: quand)

  test "le trait paraît dans la Messagerie et en page pleine, et seulement quand il y a du neuf" do
    seuil! 1.hour.ago
    sign_in_as @moi

    # ── La Messagerie, AVEC des nouveaux messages ── (le panneau de la barre
    # latérale a été retiré avec les pings, 2026-10-05)
    visit messagerie_ping_path(@conv)
    assert_selector "[data-testid=messagerie-panneau] [data-testid=ping-room]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=ping-unread-divider]"
    # Le trait est bien ENTRE les deux messages, à l'écran et pas seulement dans le DOM.
    assert geometrie_ok?, "le trait doit tomber entre le dernier lu et le premier non lu"
    screenshot_fullpage("871-messagerie-avec-nouveaux")

    # ── La Messagerie, SANS nouveaux messages (l'ouverture précédente a marqué lu) ──
    visit messagerie_ping_path(@conv)
    assert_selector "[data-testid=ping-room]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=ping-unread-divider]"
    screenshot_fullpage("871-messagerie-sans-nouveaux")

    # ── La page pleine, AVEC ──
    seuil! 1.hour.ago
    visit messagerie_ping_path(@conv)
    assert_selector "[data-testid=ping-room]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=ping-unread-divider]"
    screenshot_fullpage("871-page-avec-nouveaux")

    # ── La page pleine, SANS ──
    visit messagerie_ping_path(@conv)
    assert_selector "[data-testid=ping-room]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=ping-unread-divider]"
    screenshot_fullpage("871-page-sans-nouveaux")
  end

  # L'oracle géométrique : le trait est-il visuellement entre les deux messages ?
  # Un test sur l'ordre du DOM passerait sur un fil en `column-reverse` mal câblé.
  def geometrie_ok?
    page.evaluate_script(<<~JS)
      (() => {
        const y = (sel) => { const n = document.querySelector(sel); return n && n.getBoundingClientRect().top }
        // Le fil est en `column-reverse` : on range les lignes par leur place À L'ÉCRAN.
        const lignes = [...document.querySelectorAll("[data-testid='ping-message']")]
          .sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top)
        const trait = document.querySelector("[data-testid='ping-unread-divider']")
        if (!trait || lignes.length < 3) return false
        const yTrait = trait.getBoundingClientRect().top
        const lu = lignes[1].getBoundingClientRect().top      // « Oui, je regarde ça… »
        const neuf = lignes[2].getBoundingClientRect().top    // « Il rappelle demain matin »
        return lu < yTrait && yTrait < neuf
      })()
    JS
  end
end
