require "test_helper"

# Academy (2026-10-22) — la page publique d'un sondage, lien ouvert : n'importe
# qui répond avec son nom et corrige SA ligne ; un membre connecté est reconnu ;
# un sondage clôturé ne prend plus rien ; le rappel s'éteint après la réponse.
class PublicPollTest < ActionDispatch::IntegrationTest
  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @poll = @hub.polls.new(kind: "dates", title: "Journée de greffe")
    @poll.apply({}, rows: [ { date: "2026-11-14", start_time: "09:00" }, { date: "2026-11-15" } ],
                member_ids: [ members(:one_member).id ])
    @samedi, @dimanche = @poll.items.to_a
  end

  teardown { MySemisto::AuthThrottle.reset! }

  test "sans compte : répondre avec son nom, voir le tableau, corriger sa ligne" do
    get public_poll_path(@poll.token)
    assert_response :success
    assert_select "[data-testid=public-poll-title]", text: "Journée de greffe"
    assert_select "[data-testid=public-poll-name]"
    assert_select "[data-testid=public-poll-login]"

    post public_poll_path(@poll.token), params: { name: "Alice", answers: { @samedi.id => "yes", @dimanche.id => "maybe" } }
    assert_redirected_to public_poll_path(@poll.token, anchor: "reponses")
    response_row = @poll.responses.sole
    assert_equal [ "Alice", nil ], [ response_row.name, response_row.member_id ]

    follow_redirect!
    assert_select "[data-testid=poll-response-row]", 1
    assert_select "[data-testid=poll-cell][data-choice=yes]", 1
    assert_select "[data-testid=public-poll-submit][value=?]", "Mettre à jour ma réponse"

    # Le même navigateur corrige SA ligne, sans en créer une seconde.
    post public_poll_path(@poll.token), params: { name: "Alice M.", answers: { @samedi.id => "no" } }
    assert_equal 1, @poll.responses.count
    assert_equal [ "Alice M.", "no" ], [ response_row.reload.name, response_row.answer_for(@samedi).choice ]
  end

  test "un autre navigateur ajoute une autre ligne, et voit celle des autres" do
    @poll.responses.new.record!(name: "Bruno", values: { @samedi.id => "yes" })
    post public_poll_path(@poll.token), params: { name: "Chloé", answers: { @dimanche.id => "yes" } }
    assert_equal %w[Bruno Chloé], @poll.responses.reload.map(&:name)
    follow_redirect!
    assert_select "[data-testid=poll-response-row]", 2
  end

  test "sans nom, la page revient avec l'erreur" do
    post public_poll_path(@poll.token), params: { name: "", answers: { @samedi.id => "yes" } }
    assert_response :unprocessable_entity
    assert_select "[data-testid=flash]"
    assert_equal 0, @poll.responses.count
  end

  test "un membre connecté au portail est reconnu, et le rappel s'éteint" do
    member = members(:one_member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
    get my_semisto_dashboard_path
    assert_select "[data-testid=polls-awaiting]", text: /Journée de greffe/

    get public_poll_path(@poll.token)
    assert_select "[data-testid=public-poll-member]", text: /One/
    assert_select "[data-testid=public-poll-name]", 0

    post public_poll_path(@poll.token), params: { answers: { @samedi.id => "yes" } }
    assert_equal member, @poll.responses.sole.member

    get my_semisto_dashboard_path
    assert_select "[data-testid=polls-awaiting]", 0
  end

  test "un membre de l'équipe connecté à l'application est reconnu, et voit le rappel sur son accueil" do
    user = users(:one)
    assert_equal members(:one_member), user.member
    sign_in_as user
    post switch_hub_path(@hub)
    get "/my/from-app"
    follow_redirect!
    assert_select "[data-testid=polls-awaiting]", text: /Journée de greffe/

    get public_poll_path(@poll.token)
    assert_select "[data-testid=public-poll-member]"
    post public_poll_path(@poll.token), params: { answers: { @dimanche.id => "maybe" } }
    assert_equal user.member, @poll.responses.sole.member
  end

  test "clôturé : les réponses se lisent, le formulaire disparaît, l'envoi est refusé" do
    @poll.responses.new.record!(name: "Bruno", values: { @samedi.id => "yes" })
    @poll.close!

    get public_poll_path(@poll.token)
    assert_select "[data-testid=public-poll-closed]"
    assert_select "[data-testid=public-poll-form]", 0
    assert_select "[data-testid=poll-response-row]", 1

    post public_poll_path(@poll.token), params: { name: "Alice", answers: { @samedi.id => "yes" } }
    assert_response :unprocessable_entity
    assert_equal 1, @poll.responses.count
  end

  test "un sondage de questions se répond en texte" do
    poll = @hub.polls.new(kind: "questions", title: "Ton avis")
    poll.apply({}, rows: [ { label: "Quel thème ?" } ])
    question = poll.items.first
    post public_poll_path(poll.token), params: { name: "Alice", answers: { question.id => "La greffe" } }
    follow_redirect!
    assert_select "[data-testid=poll-text-answer]", text: /La greffe/
  end

  test "un jeton inconnu : 404" do
    get public_poll_path("nimporte")
    assert_response :not_found
  end
end
