require "test_helper"

# « Comment as-tu connu cette formation ? » (Michael, 2026-12-24): asked on the
# public form of EVERY activity, several choices, never required; read on the
# session's « Réponses » page, in its CSV export and in Reporting › Canaux.
class AcademioReferralTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "academio") { |g| g.granted_by = @user }
    @activity, @list = session!("Taille douce")
  end

  def session!(name, hub: @hub)
    activity = Project.create!(hub: hub, name: name, kind: "academy", registration_mode: "open",
                               academy_status: "planned", creator: @user)
    activity.project_memberships.create!(user: @user)
    [ activity, activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording ]
  end

  def register(name, channels: nil, other: nil, list: @list, **extra)
    post public_inscription_path(list.recordable.ensure_registration_token!), params: { participant: {
      contact_name: "#{name} Exemple", email: "#{name.downcase}@exemple.org", phone: "0470 12 34 56", terms: "1",
      payment_type: "full", referral_channels: channels, referral_other: other, **extra
    }.compact }
  end

  def last_participant(list = @list) = list.children.where(recordable_type: "Participant").order(:id).last.recordable

  def sign_in
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def report
    get "/api/v1/my/academy/reporting/channels"
    assert_response :success
    JSON.parse(response.body)["academy_channels"]
  end

  test "asked on an activity without type nor free question, with the five choices, optional" do
    get public_inscription_path(@list.recordable.ensure_registration_token!)
    assert_select "[data-testid=referral] input[type=checkbox]", 5
    assert_select "[data-testid=referral] [required]", false
    assert_select "[data-testid=registration-question]", false
  end

  test "several choices are kept, unknown ones dropped, « Autre » with its text" do
    register("Ana", channels: %w[other newsletter forged], other: "  Foire   de Libramont ")
    pa = last_participant
    assert_equal %w[newsletter other], pa.referral_channels
    assert_equal "Foire de Libramont", pa.referral_other
    assert_equal [ "Newsletter Semisto", "Autre : Foire de Libramont" ], pa.referral_labels
    assert_empty pa.form_data.keys.grep(/referral/)
  end

  test "left blank: registered all the same; a text without « Autre » is dropped" do
    register("Ana", other: "spam")
    assert_redirected_to public_inscription_confirmation_path(@list.recordable.registration_token)
    assert_equal [], last_participant.referral_channels
    assert_equal "", last_participant.referral_other
  end

  test "a refused form keeps what was ticked" do
    register("Ana", channels: %w[website other], other: "Une affiche", terms: "0")
    assert_response :unprocessable_entity
    assert_select "[data-testid=referral-website][checked]"
    assert_select "[data-testid=referral-newsletter]:not([checked])"
    assert_select "[data-testid=field-referral-other][value='Une affiche']"
  end

  test "« Réponses »: the tab opens with the first registration, and each row says its channels" do
    register("Ana", channels: %w[social_media])
    sign_in
    get "/api/v1/my/academy/sessions/#{@list.id}/answers"
    answers = JSON.parse(response.body)["academy_session_answers"]
    assert_equal [ "Réseaux sociaux" ], answers["reponses"].sole["referral"]
    assert_equal 1, answers.dig("entete", "onglets").find { |o| o["cle"] == "answers" }["compte"]
  end

  test "the CSV has the channels in its last column, and never a formula" do
    register("Ana", channels: %w[newsletter other], other: "Foire")
    register("Bob", remarks: "x", contact_name: "=HYPERLINK(1) Exemple")
    sign_in
    get participant_list_answers_path(@list, format: :csv)
    rows = CSV.parse(response.body.delete_prefix("\uFEFF"), col_sep: ";")
    assert_equal ReferralChannel.question, rows[0].last
    assert_equal "Newsletter Semisto | Autre : Foire", rows[1].last
    assert_equal "'=", rows[2].first[0, 2]
  end

  test "Reporting › Canaux: all sessions, archived ones too, without cancelled nor never asked" do
    _, other_list = session!("Greffe")
    register("Ana", channels: %w[newsletter social_media])
    register("Bob", channels: %w[newsletter other], other: "Foire", list: other_list)
    register("Cleo", channels: %w[other], other: "foire")
    register("Dan")
    register("Eve", channels: %w[website])
    last_participant.update!(status: "cancelled")
    manual = @hub.contacts.create!(kind: "person", first_name: "Fay", email: "fay@exemple.org")
    Recording.compose!(bucket: @activity, creator: @user, parent: @list, title: "Fay",
                       recordable: Participant.new(contact: manual, status: "registered", source: "manual"))
    _, far = session!("Ailleurs", hub: hubs(:catalunya))
    register("Gil", channels: %w[website], list: far)
    other_list.bucket.update!(status: "archived")

    sign_in
    r = report
    assert_equal [ 4, 3, 1 ], r.values_at("asked", "answered", "unanswered")
    counts = r["channels"].to_h { |c| [ c["key"], c["count"] ] }
    assert_equal({ "social_media" => 1, "newsletter" => 2, "website" => 0, "word_of_mouth" => 0, "other" => 2 }, counts)
    assert_in_delta 2 / 3.0, r["channels"].find { |c| c["key"] == "newsletter" }["share"]
    assert_equal [ 2 ], r["others"].map { |o| o["count"] }
    assert_equal "/app/academy/reporting/channels", r["sous_onglets"].last["url"]
  end

  test "Reporting › Canaux needs the academio grant" do
    InterfaceGrant.where(user: @user, interface: "academio").delete_all
    sign_in
    get "/api/v1/my/academy/reporting/channels"
    assert_response :forbidden
  end
end
