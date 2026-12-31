require "test_helper"

# v2 : la sous-page « Retours de séance » d'une session (`GET/POST /api/v1/my/academy/sessions/:id/feedbacks`),
# jumelle de l'écran v1 `participant_lists/session_feedbacks`. Mêmes séances (datées,
# dans l'ordre), mêmes retours (du plus récent au plus ancien), même composition.
# Garde : appartenance au projet, sans grant ; noter demande d'écrire dans le projet.
class ApiAcademySessionFeedbacksTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two)
    sign_in_as @user
    post switch_hub_path(@hub)
    @activity = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", academy_status: "confirmed",
                                registration_mode: "closed", creator: @user, access: "invite_only")
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @second_one = class_session!("Week-end 2", Time.zone.local(2026, 11, 7, 9))
    @first_one = class_session!("Week-end 1", Time.zone.local(2026, 10, 3, 9))
  end

  def class_session!(title, start)
    Recording.compose!(bucket: @activity, creator: @user, title: title,
                       recordable: ScheduleEntry.new(starts_at: start, ends_at: start + 8.hours))
  end

  def read
    get "/api/v1/my/academy/sessions/#{@list.id}/feedbacks"
    assert_response :success
    JSON.parse(response.body)["academy_session_feedbacks"]
  end

  def record_note(params) = post("/api/v1/my/academy/sessions/#{@list.id}/feedbacks", params: params, headers: ORIGIN, as: :json)

  test "seances in time order, each with its feedbacks newest first, and the tab points to v2" do
    travel_to(Time.zone.local(2026, 10, 4, 10)) { record_note(class_session_id: @first_one.id, rating: 4, comment: "Très concret.", would_recommend: true) }
    travel_to(Time.zone.local(2026, 10, 5, 10)) { record_note(class_session_id: @first_one.id, rating: 2, would_recommend: false) }
    assert_response :created

    f = read
    assert f["can_write"]
    assert_equal [ 1, 2, 3, 4, 5 ], f["notes"].map { |n| n["value"] }
    assert_equal [ @first_one.id, @second_one.id ], f["class_sessions"].map { |s| s["id"] }
    assert_equal "Week-end 1 · 3 oct. 2026", f["class_sessions"].first["label"]
    one = f["class_sessions"].first
    assert_equal "2 retours", one["count_label"]
    assert_equal [ [ 2, false, "Ne recommande pas", nil ], [ 4, true, "Recommande", "Très concret." ] ],
                 one["feedbacks"].map { |r| r.values_at("rating", "recommend", "recommend_label", "comment") }
    assert_equal "Aucun retour", f["class_sessions"].second["count_label"]
    assert_equal "/app/academy/sessions/#{@list.id}/feedback", f.dig("header", "tabs").find { |o| o["key"] == "feedbacks" }["url"]

    rec = SessionFeedback.last.recording
    assert_equal [ @activity.id, @first_one.id ], [ rec.bucket_id, rec.parent_id ]
  end

  test "recommendation not said stays nil; a rating off the scale or unreadable is refused, nothing composed" do
    record_note(class_session_id: @second_one.id, rating: "5", would_recommend: "")
    assert_response :created
    assert_nil SessionFeedback.last.would_recommend

    [ 0, 6, "trois", "4.5", nil ].each do |note|
      assert_no_difference -> { SessionFeedback.count } do
        record_note(class_session_id: @second_one.id, rating: note)
      end
      assert_response :unprocessable_content
      assert_equal [ "invalid", "rating" ], JSON.parse(response.body)["error"].values_at("code", "field"), note.inspect
    end
  end

  test "a seance of another session is not found" do
    other = Project.create!(hub: @hub, name: "Autre", kind: "academy", creator: @user, access: "invite_only")
    other.project_memberships.create!(user: @user)
    elsewhere = Recording.compose!(bucket: other, creator: @user, title: "Ailleurs",
                                  recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 10, 3, 9), ends_at: Time.zone.local(2026, 10, 3, 17)))
    assert_no_difference -> { SessionFeedback.count } do
      record_note(class_session_id: elsewhere.id, rating: 3)
    end
    assert_response :not_found
  end

  test "who only reads sees the feedbacks but cannot note; no seance, nothing to note" do
    record_note(class_session_id: @first_one.id, rating: 3)
    activity = @activity
    stub_singleton(Project, :accessible_to, ->(*_a, **_k) { Project.none }) do
      stub_singleton(Project, :readable_in_hub, ->(*_a, **_k) { Project.where(id: activity.id) }) do
        f = read
        assert_not f["can_write"]
        assert_equal 1, f["class_sessions"].first["feedbacks"].size
        assert_no_difference -> { SessionFeedback.count } do
          record_note(class_session_id: @first_one.id, rating: 4)
        end
        assert_response :forbidden
        assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
      end
    end

    [ @first_one, @second_one ].each { |s| s.recordable.update!(starts_at: nil, ends_at: nil) }
    f = read
    assert_empty f["class_sessions"]
    assert_not f["can_write"]
  end

  test "outside the project, or another hub: 404" do
    outsider = User.create!(email_address: "outsider@exemple.org", password: "secret-password-123", first_name: "Hors", last_name: "Projet")
    @hub.memberships.create!(user: outsider, role: "member")
    sign_in_as outsider
    post switch_hub_path(@hub)
    get "/api/v1/my/academy/sessions/#{@list.id}/feedbacks"
    assert_response :not_found
    record_note(class_session_id: @first_one.id, rating: 3)
    assert_response :not_found

    sign_in_as users(:one)
    post switch_hub_path(@hub)
    far = Current.set(user: users(:one), hub: hubs(:catalunya)) do
      p = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "academy", creator: users(:one))
      p.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording
    end
    get "/api/v1/my/academy/sessions/#{far.id}/feedbacks"
    assert_response :not_found
  end
end
