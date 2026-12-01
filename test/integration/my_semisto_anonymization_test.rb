require "test_helper"

# ISC-228 (volet portail) — anonymisation RGPD d'un membre du portail My Semisto.
# `Member#anonymize!` efface le PII (identité + coordonnées + visibilité annuaire +
# avatar) SANS détruire aucun recordable (feedbacks/docs/participations subsistent,
# détachés du PII) ; l'email devient une pierre tombale non routable → login
# impossible ; refuse un membre-staff (rattaché à un User) ; idempotent.
class MySemistoAnonymizationTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @user     = users(:one)
    @wallonie = hubs(:wallonie)
    @ghost = Member.create!(
      email: "ghost@example.com", name: "Ghost Rider", locale: "fr",
      bio: "Ma bio", city: "Namur", phone: "+32 000 00 00 00", expertise: [ "greffe", "permaculture" ],
      latitude: 50.3, longitude: 4.8, linkedin_url: "https://li/ghost", visible_in_directory: true
    )
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def enroll(activity, member)
    list = (activity.tools.find_by(kind: "participant_list") ||
            activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"; c.first_name = "Ghost"; c.last_name = "Rider"; c.email = member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)
  end

  # Le scope canonique de l'annuaire (identique à DirectoryController).
  def directory_scope = Member.where(visible_in_directory: true).where.not(email: [ nil, "" ])

  test "ISC-228 anonymize! efface tout le PII et masque l'annuaire, sans détruire de recordable" do
    act = Project.create!(hub: @wallonie, name: "Act", kind: "academy", creator: @user, academy_status: "confirmed")
    participation = enroll(act, @ghost)
    active_before = Recording.active.count

    @ghost.anonymize!
    @ghost.reload

    assert_equal "Membre anonymisé", @ghost.name
    assert_equal "anonymized-#{@ghost.id}@anonymised.invalid", @ghost.email
    assert_equal "", @ghost.bio
    assert_equal "", @ghost.city
    assert_equal "", @ghost.phone
    assert_equal "", @ghost.linkedin_url
    assert_equal [], @ghost.expertise
    assert_nil @ghost.latitude
    assert_nil @ghost.longitude
    assert_not @ghost.visible_in_directory

    # annuaire : le scope canonique ne le voit plus
    assert_not directory_scope.exists?(id: @ghost.id)

    # AUCUN recordable détruit : la participation subsiste, détachée du PII
    assert_equal active_before, Recording.active.count
    assert_equal "active", participation.reload.status
  end

  test "ISC-228 login impossible après anonymisation (l'email d'origine ne mappe plus, tombstone .invalid)" do
    original = @ghost.email
    @ghost.anonymize!

    # pierre tombale non routable par construction (RFC 6761 : .invalid ne peut être livré)
    assert_match(/@anonymised\.invalid\z/, @ghost.reload.email)

    # l'email d'origine ne correspond plus à aucun membre → aucun lien de connexion émis
    assert_no_enqueued_emails do
      post "/my/login", params: { email: original }
    end
    assert_redirected_to "/my/login"
  end

  test "ISC-228 refuse d'anonymiser un membre rattaché à un User (circuit staff)" do
    staff = members(:one_member) # rattaché à users(:one)
    assert staff.user, "prérequis : le membre a un User"
    assert_raises(RuntimeError) { staff.anonymize! }
    assert_equal "One", staff.reload.name, "le membre-staff est inchangé"
  end

  test "ISC-228 anonymize! est idempotent" do
    @ghost.anonymize!
    email_after = @ghost.reload.email
    assert_nothing_raised { @ghost.anonymize! }
    assert_equal email_after, @ghost.reload.email
    assert_equal "Membre anonymisé", @ghost.name
    assert_equal "", @ghost.bio
  end

  test "ISC-228 purge l'avatar du membre" do
    @ghost.avatar_image.attach(io: StringIO.new("fake-image-bytes"), filename: "avatar.png", content_type: "image/png")
    assert @ghost.avatar_image.attached?
    perform_enqueued_jobs { @ghost.anonymize! }
    assert_not @ghost.reload.avatar_image.attached?
  end
end
