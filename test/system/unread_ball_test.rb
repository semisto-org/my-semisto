require "application_system_test_case"

# #1261 — ISC-1314/1316/1318. LA BOULE, VUE AU NAVIGATEUR.
#
# Ce que l'intégration ne peut pas prouver : qu'un ping écrit par quelqu'un
# d'autre ALLUME la boule sans rechargement, qu'une lecture ailleurs l'ÉTEINT
# dans cet onglet-ci, et — la contrainte la plus fragile de l'issue — qu'elle ne
# coûte pas un pixel à une rangée qui déborde déjà à 390 px.
#
# L'ORACLE DE DÉBORDEMENT N'EST PAS `scrollX`. La rangée de la My Bar déborde de
# 11 px à 390 px sur `main` (défaut préexistant, ouvert en #1269 : `scrollWidth`
# 401 pour `clientWidth` 390, `tray-panel-timesheets` et `my-bar-pings`
# nommés) ; un banc qui écrirait `assert_equal 0, scrollX` serait rouge AVANT
# cette PR, et ne dirait donc rien d'elle. Ce qu'on mesure ici est la SEULE
# question que l'issue pose : le débordement a-t-il bougé ? On compare donc la
# même page à elle-même, boule éteinte puis boule allumée.
class UnreadBallTest < ApplicationSystemTestCase
  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = @first_one.memberships.order(:created_at, :id).first.hub
    # Même ménage que `ping_realtime_test` : la session s'ouvre sur le PREMIER
    # hub du user ; sans ça la conversation serait hors champ.
    [ @first_one, @second_one ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      Membership.where(user: u).where.not(hub_id: @hub.id).delete_all
    end
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @first_one, @second_one ])
    @conversation.ping_messages.destroy_all
  end

  def send_ping!(number = 3)
    number.times { |i| @conversation.ping_messages.create!(creator: @second_one, body: "Message #{i}") }
  end

  # `scrollWidth` de la barre ET du document : une boule qui dépasserait la
  # boîte de son bouton allongerait l'un ou l'autre. Clés en CHAÎNES — c'est ce
  # que rend `evaluate_script`, et un `nil` comparé à un `nil` passerait pour une
  # mesure identique.
  def overflows
    measures = page.evaluate_script(<<~JS)
      (() => {
        const barre = document.querySelector('footer.tn-my-bar')
        return { barre: barre.scrollWidth, document: document.documentElement.scrollWidth }
      })()
    JS
    assert_kind_of Integer, measures["bar"], "la My Bar n'a pas été mesurée"
    assert_kind_of Integer, measures["document"]
    measures
  end

  test "un ping allume la boule sans rechargement, une lecture ailleurs l'éteint" do
    sign_in_as @first_one
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=my-bar-pings]"
    assert_no_selector "[data-testid=my-bar-pings-badge]"
    assert_no_selector "[data-testid=cadre-notifications-dot]"

    send_ping! 3

    assert_selector "[data-testid=my-bar-pings-badge]", text: "3", wait: SERVER_WAIT
    # 2026-11-02 : un ping n'allume plus la cloche : la boule suffit.
    assert_no_selector "[data-testid=cadre-notifications-dot]"
    # La pastille de la barre latérale (ISC-1315) n'est PAS rediffusée : elle est
    # rendue au chargement, et la diffusion ne vise que les deux cibles nommées
    # par ISC-1316 — le lanceur et la boule. Son état est gardé au rendu, par
    # `unread_tally_test` (« les quatre combinaisons »).

    # Lue ailleurs (l'autre onglet, la page pleine) : la boule descend jusqu'à
    # s'éteindre ICI aussi, sans qu'on ait rien rechargé.
    @conversation.mark_read_for(@first_one)
    assert_no_selector "[data-testid=my-bar-pings-badge]", wait: SERVER_WAIT
    assert_no_selector "[data-testid=cadre-notifications-dot]", wait: SERVER_WAIT
  end

  test "ISC-1318 — à 390 px la boule se voit, et la rangée n'a pas gagné un pixel" do
    sign_in_as @first_one
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=my-bar-pings]"

    on_mobile do |width|
      assert_equal 390, width, "prémisse : la page est bien composée à 390 px"
      assert_no_selector "[data-testid=my-bar-pings-badge]"
      before = overflows

      send_ping! 3
      assert_selector "[data-testid=my-bar-pings-badge]", text: "3", wait: SERVER_WAIT
      # 2026-11-02 : un ping n'allume plus le lanceur d'en-tête : la boule
      # « Messagerie » suffit (Michael). Le recouvrement du titre par le
      # lanceur allumé reste gardé par `topbar_news_pill_mobile_test`.
      assert_no_selector "[data-testid=notif-launcher-dot]"

      after = overflows
      assert_equal before["bar"], after["bar"],
        "la boule a élargi la My Bar — elle doit rester dans la boîte de son bouton"
      assert_equal before["document"], after["document"],
        "la boule a élargi le document"
    end
  end

  # Les captures jointes à la PR — desktop et 390 px, boule allumée, lanceur
  # d'en-tête allumé.
  test "captures : la My Bar avec sa boule, aux deux largeurs" do
    sign_in_as @first_one
    visit root_path(ancienne: 1)
    send_ping! 3
    assert_selector "[data-testid=my-bar-pings-badge]", text: "3", wait: SERVER_WAIT

    screenshot_responsive("1261-boule-non-lus")
  end
end
