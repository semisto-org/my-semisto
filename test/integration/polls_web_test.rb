require "test_helper"

# Les Sondages (2026-10-22, ouverts à toute l'équipe le 2026-10-27) : hub-scopés ;
# créer un sondage de dates avec ses invités, lire les réponses, modifier,
# clôturer, rouvrir, supprimer.
class PollsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @user.interface_grants.destroy_all
  end

  def create_poll(kind: "dates", rows: { "0" => { date: "2026-11-14", start_time: "09:00", end_time: "12:00" }, "1" => { date: "2026-11-15" } })
    post polls_path, params: { poll: { kind: kind, title: "Journée de greffe", description: "Au verger",
                                                closes_on: "", items: rows, member_ids: [ "", members(:two_member).id ] } }
    @hub.polls.last
  end

  test "l'onglet, le choix de la sorte, puis la création d'un sondage de dates" do
    get polls_path
    assert_response :success
    assert_select "[data-testid=empty-action]"

    get new_poll_path
    assert_select "[data-testid=poll-kind-dates]"
    assert_select "[data-testid=poll-kind-questions]"
    get new_poll_path(kind: "dates")
    assert_select "[data-testid=poll-items] [data-testid=poll-item-date]", 2
    assert_select "[data-testid=poll-invited-field]"

    assert_difference -> { @hub.polls.count }, 1 do
      create_poll
    end
    poll = @hub.polls.last
    assert_redirected_to poll_path(poll)
    assert_equal @user, poll.created_by
    assert_equal 2, poll.items.count
    assert_equal [ members(:two_member) ], poll.invited_members.to_a

    follow_redirect!
    assert_select "[data-testid=poll-heading]", text: "Journée de greffe"
    assert_select "[data-testid=poll-public-url]", text: /\/poll\/#{poll.token}\z/
    assert_select "[data-testid=poll-col]", 2
    assert_select "[data-testid=poll-invitee][data-answered=false]", text: /Two/
  end

  test "sans date, le formulaire revient avec l'erreur et rien n'est créé" do
    assert_no_difference -> { Poll.count } do
      create_poll(rows: { "0" => { date: "" } })
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=poll-errors]", text: /au moins une date/
  end

  test "les réponses s'affichent ; modifier, clôturer, rouvrir, supprimer" do
    poll = create_poll
    samedi = poll.items.first
    poll.responses.new.record!(name: "Alice", values: { samedi.id => "yes" })
    poll.responses.new(member: members(:two_member)).record!(name: "Two", values: { samedi.id => "maybe" })

    get poll_path(poll)
    assert_select "[data-testid=poll-response-row]", 2
    assert_select "[data-testid=poll-best]", 1
    assert_select "[data-testid=poll-invitee][data-answered=true]", text: /Two/
    assert_select "[data-testid=academio-polls]", 0

    get edit_poll_path(poll)
    assert_select "[data-testid=poll-edit-warning]"
    patch poll_path(poll), params: { poll: { title: "Greffe d'hiver", kind: "questions",
                                                      items: { "0" => { id: samedi.id, date: samedi.date.to_s } }, member_ids: [ "" ] } }
    assert_redirected_to poll_path(poll)
    poll.reload
    assert_equal [ "Greffe d'hiver", "dates", 1 ], [ poll.title, poll.kind, poll.items.count ]
    assert_empty poll.invited_members

    post close_poll_path(poll)
    assert poll.reload.closed?
    post reopen_poll_path(poll)
    assert poll.reload.open?

    assert_difference -> { Poll.count }, -1 do
      delete poll_path(poll)
    end
    assert_redirected_to polls_path
    assert_equal 0, PollResponse.where(poll_id: poll.id).count
  end

  test "un sondage de questions" do
    poll = create_poll(kind: "questions", rows: { "0" => { label: "Quel thème ?" }, "1" => { label: "Une remarque ?" } })
    assert_equal [ "Quel thème ?", "Une remarque ?" ], poll.items.map(&:label)
    poll.responses.new.record!(name: "Alice", values: { poll.items.first.id => "La taille" })

    get poll_path(poll)
    assert_select "[data-testid=poll-question]", 2
    assert_select "[data-testid=poll-text-answer]", text: /La taille/
  end

  test "un sondage d'un autre hub n'est pas joignable ; hors du hub, pas d'accès" do
    other = hubs(:catalunya).polls.new(kind: "dates", title: "Ailleurs")
    other.apply({}, rows: [ { date: "2026-12-01" } ])
    get poll_path(other)
    assert_response :not_found
  end

  # 2026-10-27 (Michael) — tout membre du hub lit et crée ; modifier, clôturer
  # et supprimer restent à l'auteur, aux admins du hub et à la coordination.
  test "un autre membre lit le sondage mais ne le modifie pas" do
    poll = create_poll
    other = users(:two)
    other.update!(superadmin: false)
    other.interface_grants.destroy_all
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }.update!(role: "member")
    sign_in_as other
    post switch_hub_path(@hub)

    get poll_path(poll)
    assert_response :success
    assert_select "[data-testid=poll-edit]", 0
    get edit_poll_path(poll)
    assert_redirected_to poll_path(poll)
    assert_no_difference -> { @hub.polls.count } do
      delete poll_path(poll)
    end

    InterfaceGrant.create!(user: other, interface: "academio", hub: @hub)
    get edit_poll_path(poll)
    assert_response :success
  end

  test "les anciennes adresses de l'Academy mènent aux Sondages" do
    poll = create_poll
    get "/academio/sondages"
    assert_redirected_to "/team-tools/polls"
    get "/academio/sondages/#{poll.id}"
    assert_redirected_to "/team-tools/polls/#{poll.id}"
  end
end
