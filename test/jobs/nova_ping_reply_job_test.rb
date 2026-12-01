require "test_helper"

class NovaPingReplyJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @other = users(:two)
  end

  def conversation_with(*users, name: nil)
    conv = PingConversation.create!(hub: @hub, name: name)
    users.each { |u| conv.ping_participants.create!(user: u) }
    conv
  end

  # Override NovaBrain.respond for the block (no network), restoring it after.
  def with_nova_respond(impl)
    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond, impl)
    yield
  ensure
    NovaBrain.define_singleton_method(:respond, original)
  end

  # Stub a class method (this Minitest build ships without minitest/mock), so the
  # real tool-use loop runs against a scripted Claude response (no network).
  def stub_cm(obj, name, impl)
    sc = obj.singleton_class
    original = sc.instance_method(name)
    sc.send(:define_method, name) { |*a, **k| impl.respond_to?(:call) ? impl.call(*a, **k) : impl }
    yield
  ensure
    sc.send(:define_method, name, original)
  end

  # ISC-85 — Nova ACTS from a ping with the same guarantees as in chat (ISC-48):
  # a real to-do, creator = Nova, traced in activity, trashable (active), bounded
  # to her accessible projects. Reuses NovaBrain/NovaTools/actor: (no parallel path).
  test "Nova acts from a ping: creates a todo attributed to Nova, traced and trashable" do
    project = Project.create!(hub: @hub, name: "Cercle Verger", kind: "circle", creator: @user)
    project.project_memberships.find_or_create_by!(user: User.nova) # auto-membre (ISC-83), idempotent
    conv = conversation_with(@user, User.nova)
    msg = conv.ping_messages.create!(creator: @user, body: "@nova crée une tâche : commander les plants")

    turns = [
      { "stop_reason" => "tool_use", "content" => [
        { "type" => "tool_use", "id" => "tu_1", "name" => "create_todo",
          "input" => { "project_id" => project.id, "title" => "Commander les plants" } } ] },
      { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "C'est fait ✅" } ] }
    ]
    stub_cm(NovaBrain, :api_key, "test-key") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { turns.shift }) do
        NovaPingReplyJob.perform_now(msg.id)
      end
    end

    rec = Recording.where(recordable_type: "Todo", bucket_id: project.id).order(:created_at).last
    refute_nil rec, "Nova a créé le to-do depuis le ping"
    assert_equal "Commander les plants", rec.title
    assert_equal User.nova, rec.creator
    assert_equal "active", rec.status, "reste un recording normal → annulable via la corbeille"
    assert Event.exists?(target: rec, actor: User.nova, action: "created"), "action tracée dans l'activité"
  end

  # ISC-85 — acting from a ping stays bounded to Nova's accessible projects (ISC-84).
  test "acting from a ping is refused on a project Nova cannot access" do
    foreign = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: @user)
    # Nova est auto-ajoutée à la création (ISC-83) ; un admin la RETIRE → elle perd l'accès (retirable).
    foreign.project_memberships.where(user: User.nova).destroy_all
    conv = conversation_with(@user, User.nova)
    msg = conv.ping_messages.create!(creator: @user, body: "@nova crée une tâche")

    turns = [
      { "stop_reason" => "tool_use", "content" => [
        { "type" => "tool_use", "id" => "tu_1", "name" => "create_todo",
          "input" => { "project_id" => foreign.id, "title" => "Nope" } } ] },
      { "stop_reason" => "end_turn", "content" => [ { "type" => "text", "text" => "Je n'ai pas accès à ce projet." } ] }
    ]
    stub_cm(NovaBrain, :api_key, "test-key") do
      stub_cm(NovaBrain, :post, ->(_k, _b, **_kw) { turns.shift }) do
        NovaPingReplyJob.perform_now(msg.id)
      end
    end

    assert_equal 0, Recording.where(recordable_type: "Todo", bucket_id: foreign.id).count
  end

  # ISC-81 — 1:1 ping with Nova: every human message summons her, no @nova needed.
  test "a 1:1 ping with Nova summons her on every message" do
    conv = conversation_with(@user, User.nova)
    assert_enqueued_with(job: NovaPingReplyJob) do
      conv.ping_messages.create!(creator: @user, body: "Salut toi")
    end
  end

  # No loop — Nova never replies to her own message.
  test "Nova's own ping message does not summon her" do
    conv = conversation_with(@user, User.nova)
    assert_no_enqueued_jobs only: NovaPingReplyJob do
      conv.ping_messages.create!(creator: User.nova, body: "Coucou 🌱")
    end
  end

  # ISC-82 — group ping with Nova: silent unless @nova-mentioned.
  test "a group ping with Nova stays silent without an @nova mention" do
    conv = conversation_with(@user, @other, User.nova, name: "Cercle IT")
    assert_no_enqueued_jobs only: NovaPingReplyJob do
      conv.ping_messages.create!(creator: @user, body: "on se voit demain ?")
    end
  end

  test "a group ping with Nova summons her on an @nova mention" do
    conv = conversation_with(@user, @other, User.nova, name: "Cercle IT")
    assert_enqueued_with(job: NovaPingReplyJob) do
      conv.ping_messages.create!(creator: @user, body: "@nova une plante d'ombre ?")
    end
  end

  # ISC-86 — anti-eavesdrop: no Nova in the room, no summon, even with an @nova text.
  test "a human-only ping never summons Nova, even when text says @nova" do
    conv = conversation_with(@user, @other)
    assert_no_enqueued_jobs only: NovaPingReplyJob do
      conv.ping_messages.create!(creator: @user, body: "@nova tu peux nous aider ?")
    end
  end

  # The job posts a reply authored by the Nova bot user.
  test "the job posts a reply authored by Nova" do
    conv = conversation_with(@user, User.nova)
    msg = conv.ping_messages.create!(creator: @user, body: "Salut toi")
    with_nova_respond(->(**) { "Coucou Michael 🌱" }) do
      assert_difference -> { conv.ping_messages.where(creator: User.nova).count }, 1 do
        NovaPingReplyJob.perform_now(msg.id)
      end
    end
  end

  # ISC-84 — a ping runs hub-scoped with NO project: never crosses the inter-hub bridge.
  test "the job answers hub-scoped and out of project" do
    conv = conversation_with(@user, User.nova)
    msg = conv.ping_messages.create!(creator: @user, body: "Salut toi")
    captured = nil
    with_nova_respond(->(**kw) { captured = kw; "ok" }) do
      NovaPingReplyJob.perform_now(msg.id)
    end
    assert_equal @hub, captured[:hub]
    assert_nil captured[:project], "un ping ne doit jamais ouvrir le pont inter-hubs (ISC-84)"
  end
  # 2026-09-15 — dans un ping, « **gras** » de Nova restait littéral : le
  # message était stocké en texte et le partial des pings ne connaissait que les
  # mentions. Sa réponse est désormais riche, comme au salon.
  test "la réponse de Nova dans un ping est riche : le gras se lit en gras" do
    conv = conversation_with(@user, User.nova)
    msg = conv.ping_messages.create!(creator: @user, body: "Salut toi")
    with_nova_respond(->(**) { "Bonjour **Michael** 🌱" }) do
      NovaPingReplyJob.perform_now(msg.id)
    end
    reponse = conv.ping_messages.where(creator: User.nova).last
    assert reponse.rich_body?
    assert_includes reponse.rich_body.to_s, "<strong>Michael</strong>"
    assert_equal "Bonjour Michael 🌱", reponse.body, "miroir plat pour Nova, la recherche et l'API"
  end
end
