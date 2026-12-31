require "test_helper"

# 2026-10-28 (Michael) — l'Espace formateur de My Semisto. Ce que ces tests
# épinglent : qui est formateur (animateur de l'activité OU d'une séance), ce
# qu'il voit (ressources partagées, activités, infos générales, dépôt), et que
# « Mes formations » reste l'espace des participant·es.
class MySemistoTrainerSpaceTest < ActionDispatch::IntegrationTest
  include PortailSurHoteDedie

  setup do
    MySemisto::AuthThrottle.reset!
    @member   = members(:one_member) # one@example.com → users(:one)
    @stranger = members(:two_member)
    @user     = users(:one)
    @hub      = hubs(:wallonie)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def create_activity(name: "Taille fruitière", starts_on: nil, ends_on: nil, **attrs)
    Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, academy_status: "confirmed",
                    starts_on: starts_on, ends_on: ends_on, **attrs)
  end

  def trainer_contact(member = @member) = Contact.pour_utilisateur!(@hub, User.find_by!(member_id: member.id))

  def make_trainer(activity, member: @member)
    activity.update!(facilitator_ids: (activity.facilitator_ids | [ trainer_contact(member).id ]))
  end

  def add_session(activity, title:, starts_at:, ends_at: nil, **attrs)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, **attrs), title: title)
  end

  def enroll(activity, member: nil, email: nil, status: "registered")
    list = activity.participant_list_root(creator: @user)
    contact =
      if member
        Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
          c.kind = "person"; c.first_name = "Part"; c.last_name = "Icipant"; c.email = member.email
        end
      else
        Contact.create!(hub: activity.hub, kind: "person", first_name: "Part", last_name: "Icipant", email: email)
      end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: status), title: contact.display_name)
  end

  # Le projet « maison » du pôle Academy et son coffre Docs et fichiers.
  def academy_vault
    @hub.ensure_default_poles!
    pole = @hub.poles.find_by!(canonical_key: "academy")
    project = Project.create!(hub: @hub, name: "Academy", kind: "circle", creator: @user, pole: pole,
                             featured: true, access: "invite_only")
    project.project_memberships.create!(user: @user)
    project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  def upload_in(folder, title)
    upload = Upload.new
    upload.file.attach(fixture_file_upload("sample.txt", "text/plain"))
    Recording.compose!(bucket: folder.bucket, creator: @user, parent: folder, recordable: upload, title: title)
  end

  # ── Qui est formateur ──────────────────────────────────────────────────────
  test "a member who trains nothing has no trainer space and keeps Mes formations" do
    sign_in_portal(@stranger)
    get "/my/trainer"
    assert_response :not_found
    get "/my/academy"
    assert_response :success
    assert_select "a[href='/trainer']", 0
    assert_select "a[href='/academy']"
  end

  test "an activity trainer gets the trainer space instead of Mes formations" do
    activity = create_activity(starts_on: 10.days.from_now.to_date, ends_on: 10.days.from_now.to_date)
    make_trainer(activity)
    sign_in_portal

    get "/my/trainer"
    assert_response :success
    assert_select "a[href='/trainer']"
    assert_select "a[href='/academy']", 0
    assert_select "[data-testid=trainer-upcoming] [data-testid=trainer-activity-card]", text: /Taille fruitière/

    get "/my/academy"
    assert_redirected_to "/my/trainer"
    get "/my/academy/#{activity.id}"
    assert_redirected_to "/my/trainer/#{activity.id}"
  end

  test "facilitating one séance is enough to be a trainer of the activity" do
    activity = create_activity(name: "Parcours long")
    add_session(activity, title: "Module greffe", starts_at: 5.days.from_now, facilitator_ids: [ trainer_contact.id ])
    sign_in_portal

    get "/my/trainer"
    assert_response :success
    assert_select "[data-testid=trainer-activity-card]", text: /Parcours long/
    get "/my/trainer/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=document-upload]"
  end

  test "a trainer who also follows a training keeps Mes formations" do
    given = create_activity(name: "Je donne")
    make_trainer(given)
    followed = create_activity(name: "Je suis")
    enroll(followed, member: @member)
    sign_in_portal

    get "/my/academy"
    assert_response :success
    assert_select "a[href='/academy']"
    assert_select "a[href='/trainer']"
    get "/my/academy/#{followed.id}"
    assert_response :success
  end

  test "an activity the member does not train is a 404 in the trainer space" do
    make_trainer(create_activity(name: "La mienne"))
    other = create_activity(name: "Pas la mienne")
    sign_in_portal
    get "/my/trainer/#{other.id}"
    assert_response :not_found
  end

  # ── La fiche formateur ─────────────────────────────────────────────────────
  test "the activity page shows dates, places and confirmed participants" do
    venue = TrainingLocation.create!(hub: @hub, name: "Jardins d'ici", address: "Naninne")
    activity = create_activity(name: "Greffe", training_location: venue, max_participants: 12)
    make_trainer(activity)
    add_session(activity, title: "Jour 1", starts_at: Time.zone.local(2027, 3, 13, 9), ends_at: Time.zone.local(2027, 3, 13, 17),
                          location: "Verger de Wépion")
    enroll(activity, email: "a@example.com", status: "confirmed")
    enroll(activity, email: "b@example.com", status: "registered")
    enroll(activity, email: "c@example.com", status: "cancelled")
    sign_in_portal

    get "/my/trainer/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=trainer-dates]", text: /Samedi 13 mars 2027, 9h – 17h/
    assert_select "[data-testid=trainer-places]", text: /Jardins d'ici, Naninne/
    assert_select "[data-testid=trainer-places]", text: /Verger de Wépion/
    assert_select "[data-testid=trainer-confirmed]", text: /2 participant·es confirmé·es/
    assert_select "[data-testid=trainer-confirmed]", text: /sur 12 places/
  end

  test "a document uploaded from the trainer space comes back to it" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    get "/my/trainer/#{activity.id}"
    assert_select "[data-testid=document-upload] input[name=from][value=trainer]"

    assert_difference("TrainingDocument.count", 1) do
      post "/my/academy/#{activity.id}/documents",
           params: { files: [ fixture_file_upload("sample.txt", "text/plain") ], name: "Support", from: "trainer" }
    end
    assert_redirected_to "/my/trainer/#{activity.id}"
    follow_redirect!
    assert_select "[data-testid=document-item]", text: /Support/
  end

  # ── Les ressources partagées ───────────────────────────────────────────────
  test "the trainer sees and downloads the files of the shared folder, nothing else" do
    root = academy_vault
    folder = MySemisto::TrainerResources.new(@hub).ensure!(creator: @user)
    shared = upload_in(folder, "Modèle PowerPoint")
    logos = Recording.compose!(bucket: folder.bucket, creator: @user, parent: folder, recordable: Vault.new, title: "Logos")
    upload_in(logos, "Logo Semisto")
    secret = upload_in(root, "Budget interne")

    make_trainer(create_activity)
    sign_in_portal
    get "/my/trainer"
    assert_select "[data-testid=trainer-resource]", 2
    assert_select "[data-testid=trainer-resource]", text: /Modèle PowerPoint/
    assert_select "[data-testid=trainer-resource]", text: /Logo Semisto/
    assert_no_match "Budget interne", response.body

    get "/my/trainer/resources/#{shared.id}"
    assert_response :redirect
    assert_match %r{/rails/active_storage/blobs/}, response.location
    get "/my/trainer/resources/#{secret.id}"
    assert_response :not_found
  end

  test "a non-trainer cannot download a shared resource" do
    academy_vault
    folder = MySemisto::TrainerResources.new(@hub).ensure!(creator: @user)
    shared = upload_in(folder, "Modèle PowerPoint")
    sign_in_portal(@stranger)
    get "/my/trainer/resources/#{shared.id}"
    assert_response :not_found
  end

  test "the shared folder is created once, in the Academy project's documents" do
    root = academy_vault
    resources = MySemisto::TrainerResources.new(@hub)
    first = resources.ensure!(creator: @user)
    assert_equal root.id, first.parent_id
    assert first.recordable.shared_with_trainers
    assert_equal "Espace formateur", first.title
    assert_equal first, resources.ensure!(creator: @user)
  end

  test "opening Documents in the Academy lens creates the shared folder and says it is shared" do
    root = academy_vault
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    assert_difference -> { root.children.where(recordable_type: "Vault").count }, 1 do
      get academio_documents_path(ancienne: 1)
      get academio_documents_path(ancienne: 1)
    end
    folder = MySemisto::TrainerResources.folder_for(@hub)
    get academio_documents_path(dossier: folder.id, ancienne: 1)
    assert_select "[data-testid=academio-documents-trainer-notice]"
  end

  # La page v1 redirige vers l'écran React, qui fait naître le dossier par son propre geste
  # (POST /api/v1/my/academy/documents/trainers_folder, prouvé dans api_my_academy_lentille_test) : la redirection,
  # elle, n'écrit rien.
  test "la page v1 redirigée n'écrit pas : le dossier naît par le geste de l'écran React" do
    root = academy_vault
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    assert_no_difference -> { root.children.where(recordable_type: "Vault").count } do
      get academio_documents_path
    end
    assert_redirected_to "/app/academy/documents"
  end
end
