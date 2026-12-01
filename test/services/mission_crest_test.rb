require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 7 : l'écusson d'une mission, généré
# par Magnific. Aucun test n'appelle Magnific : le client est un double.
class MissionCrestTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  FakeClient = Struct.new(:statuses, :started) do
    def start(prompt)
      self.started = prompt
      "task-1"
    end

    def status(_id) = statuses.shift
    def download(_url) = File.binread(Rails.root.join("test/fixtures/files/avatar.png"))
  end

  setup do
    @mission = Mission.create!(hub: hubs(:wallonie), title: "Tenir la grainothèque", places: 1, category: "nursery_school")
  end

  test "la tâche est relue jusqu'à l'image, puis l'écusson est attaché" do
    client = FakeClient.new([ [ "IN_PROGRESS", [] ], [ "COMPLETED", [ "https://cdn.magnific.com/x.png" ] ] ])
    crest = MissionCrest.new(@mission, client: client)
    assert_enqueued_with(job: MissionCrestJob) { assert crest.start! }
    assert_match "Tenir la grainothèque", client.started
    assert_match "nursery", client.started
    assert_equal "pending", @mission.reload.crest_status

    crest = MissionCrest.new(@mission, client: client)
    assert_not crest.poll!, "encore en cours"
    assert crest.poll!
    @mission.reload
    assert @mission.crest.attached?
    assert_nil @mission.crest_status
  end

  test "un échec se dit, l'admin peut relancer" do
    client = FakeClient.new([ [ "FAILED", [] ] ])
    crest = MissionCrest.new(@mission, client: client)
    crest.start!
    assert MissionCrest.new(@mission.reload, client: client).poll!
    assert_equal "failed", @mission.reload.crest_status
    assert_not @mission.crest.attached?
  end

  test "trop d'essais : délai dépassé" do
    @mission.update_columns(crest_status: "pending", crest_task_id: "t", crest_attempts: MissionCrest::MAX_ATTEMPTS - 1)
    assert MissionCrest.new(@mission, client: FakeClient.new([ [ "IN_PROGRESS", [] ] ])).poll!
    assert_equal "Magnific : délai dépassé", @mission.reload.crest_error
  end
end
