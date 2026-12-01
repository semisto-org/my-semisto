require "test_helper"

# ISC-240 (#131) — le journal d'impersonation : ouverture, fermeture, détection
# des sessions « oubliées » (> 24 h sans sortie).
class ImpersonationSessionTest < ActiveSupport::TestCase
  setup do
    @superadmin = users(:one)
    @superadmin.update!(superadmin: true)
    @target = users(:two)
    @hub = hubs(:wallonie)
  end

  def build_session(**attrs)
    ImpersonationSession.create!(
      { superadmin: @superadmin, target_user: @target, hub: @hub, started_at: Time.current }.merge(attrs)
    )
  end

  test "a fresh session is open and not stale" do
    imp = build_session
    assert imp.open?
    assert_not imp.stale?
    assert_includes ImpersonationSession.open, imp
    assert_not_includes ImpersonationSession.closed, imp
  end

  test "stop! sets ended_at once and is idempotent" do
    imp = build_session
    imp.stop!
    ended = imp.ended_at
    assert_not_nil ended
    assert_not imp.open?
    imp.stop! # ne rouvre ni ne réécrit
    assert_equal ended, imp.reload.ended_at
    assert_includes ImpersonationSession.closed, imp
  end

  test "an open session older than 24h is stale and listed by the stale scope" do
    fresh = build_session
    old   = build_session(started_at: 25.hours.ago)
    assert old.stale?
    assert_not fresh.stale?
    assert_includes ImpersonationSession.stale, old
    assert_not_includes ImpersonationSession.stale, fresh
  end

  test "a closed session is never stale even if it started long ago" do
    imp = build_session(started_at: 30.hours.ago, ended_at: 1.hour.ago)
    assert_not imp.stale?
    assert_not_includes ImpersonationSession.stale, imp
  end
end
