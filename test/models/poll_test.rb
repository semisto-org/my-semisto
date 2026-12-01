require "test_helper"

# Academy (2026-10-22) — les sondages : créneaux ou questions, réponses, décompte
# façon Doodle, clôture, rappel des invités.
class PollTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @poll = @hub.polls.new(kind: "dates", title: "Journée de greffe")
    assert @poll.apply({}, rows: [ { date: "2026-11-14", start_time: "09:00", end_time: "12:00" },
                                   { date: "2026-11-15" }, { date: "" } ])
    @samedi, @dimanche = @poll.items.to_a
  end

  test "les lignes vides sont ignorées, l'ordre est gardé, un jeton est posé" do
    assert_equal [ Date.new(2026, 11, 14), Date.new(2026, 11, 15) ], @poll.items.map(&:date)
    assert_equal "09:00–12:00", @samedi.time_range
    assert_equal "", @dimanche.time_range
    assert_match(/\A[A-Za-z0-9]{12}\z/, @poll.token)
  end

  test "un sondage sans aucune date ou question est refusé" do
    poll = @hub.polls.new(kind: "questions", title: "Avis")
    assert_not poll.apply({}, rows: [ { label: "  " } ])
    assert_includes poll.errors.full_messages, "Ajoute au moins une question"
    assert_not poll.persisted?
  end

  test "retirer une ligne efface ses réponses, les autres restent" do
    response = @poll.responses.new(name: "Alice")
    response.record!(name: "Alice", values: { @samedi.id => "yes", @dimanche.id => "maybe" })
    assert @poll.apply({}, rows: [ { id: @dimanche.id, date: "2026-11-15" } ])
    assert_equal [ @dimanche.id ], @poll.items.reload.map(&:id)
    assert_equal [ "maybe" ], response.answers.reload.map(&:choice)
  end

  test "un créneau sans choix vaut non ; le décompte et la tête de liste" do
    @poll.responses.new.record!(name: "Alice", values: { @samedi.id => "yes" })
    @poll.responses.new.record!(name: "Bruno", values: { @samedi.id => "maybe", @dimanche.id => "yes" })
    @poll.responses.new.record!(name: "Chloé", values: { @samedi.id => "yes", @dimanche.id => "n'importe quoi" })

    tally = @poll.tally
    assert_equal({ "yes" => 2, "maybe" => 1, "no" => 0 }, tally[@samedi.id])
    assert_equal({ "yes" => 1, "maybe" => 0, "no" => 2 }, tally[@dimanche.id])
    assert_equal [ @samedi.id ], @poll.best_item_ids(tally)
  end

  test "personne en tête tant que personne n'a dit oui ni peut-être" do
    assert_equal [], @poll.best_item_ids
  end

  test "un sondage de questions garde le texte, vide compris" do
    poll = @hub.polls.new(kind: "questions", title: "Avis")
    assert poll.apply({}, rows: [ { label: "Quel thème ?" }, { label: "Une remarque ?" } ])
    q1, q2 = poll.items.to_a
    response = poll.responses.new.record!(name: "Alice", values: { q1.id => "  La taille  " })
    assert_equal [ "La taille", "" ], [ response.answer_for(q1).text, response.answer_for(q2).text ]
  end

  test "un nom est requis, et un sondage clôturé ne prend plus de réponse" do
    assert_raises(ActiveRecord::RecordInvalid) { @poll.responses.new.record!(name: " ", values: {}) }

    @poll.close!
    error = assert_raises(ActiveRecord::RecordInvalid) { @poll.responses.new.record!(name: "Alice", values: {}) }
    assert_match(/clôturé/, error.message)
  end

  test "la date limite passée ferme le sondage ; rouvrir l'efface" do
    @poll.update!(closes_on: Date.current - 1)
    assert @poll.closed?
    assert_not_includes Poll.open_now, @poll

    @poll.reopen!
    assert @poll.open?
    assert_nil @poll.closes_on
  end

  test "la sorte ne change plus une fois des réponses reçues" do
    @poll.responses.new.record!(name: "Alice", values: {})
    @poll.kind = "questions"
    assert_not @poll.valid?
    assert @poll.errors.of_kind?(:kind, :frozen_once_answered)
  end

  test "le rappel : invité, ouvert, pas encore répondu" do
    member = members(:one_member)
    assert @poll.apply({}, member_ids: [ member.id, members(:two_member).id ])
    assert_equal [ @poll ], Poll.awaiting(member).to_a

    @poll.responses.new(member: member).record!(name: member.name, values: {})
    assert_empty Poll.awaiting(member)
    assert_equal [ @poll ], Poll.awaiting(members(:two_member)).to_a

    @poll.close!
    assert_empty Poll.awaiting(members(:two_member))
  end

  test "on n'invite que des membres rattachés au hub ; la liste se remplace" do
    stranger = Member.create!(email: "ailleurs@example.com", name: "Ailleurs")
    assert @poll.apply({}, member_ids: [ members(:one_member).id, stranger.id ])
    assert_equal [ members(:one_member) ], @poll.invited_members.to_a

    assert @poll.apply({}, member_ids: [ members(:two_member).id ])
    assert_equal [ members(:two_member) ], @poll.invited_members.reload.to_a
  end

  test "une réponse par membre et par sondage" do
    member = members(:one_member)
    @poll.responses.new(member: member).record!(name: "One", values: {})
    duplicate = @poll.responses.new(member: member, name: "One")
    assert_not duplicate.valid?
  end
end
