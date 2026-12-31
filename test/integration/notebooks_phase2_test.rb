require "test_helper"

# 2026-10-23 — Carnets, phase 2 : les membres PROPOSENT un sujet de carnet,
# que le circuit éditorial mène jusqu'à la publication (relecteurs, manuscrit,
# graphiste ; chacun prévenu par email), et DEMANDENT des sujets, pour
# lesquels les autres votent.
class NotebooksPhase2Test < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @one = members(:one_member)
    @two = members(:two_member)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def pdf = fixture_file_upload("document.pdf", "application/pdf")

  def sign_in_portal(member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def sign_in_admin
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def bearer(user)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "carnets2-#{SecureRandom.hex(3)}").raw_token}" }
  end

  def json = JSON.parse(response.body)

  def admins_count = @hub.memberships.where(role: "admin").joins(:user).where.not(users: { email_address: [ nil, "" ] }).count

  def manuscript = fixture_file_upload("notes-brutes.docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document")

  def proposal!(member: @two, title: "Les haies fruitières")
    Notebook.propose(member: member, hub: @hub, attributes: { title: title, description: "<div>Planter une haie.</div>" })
  end

  # Un membre du hub, sans droits d'admin, à qui l'on donne un rôle éditorial.
  def team_member!(role, name: "Patrick")
    member = Member.create!(email: "#{name.downcase}-#{SecureRandom.hex(2)}@example.com", name: name, locale: "fr",
                            portal_enabled: true, portal_enabled_at: Time.current)
    MemberEnrollment.create!(member: member, hub: @hub, structure: member_enrollments(:two_wallonie).structure, status: "active")
    NotebookTeamMember.assign!(@hub, role, NotebookTeamMember.members_for(@hub, role).pluck(:id) + [ member.id ])
    member
  end

  def published_notebook!
    notebook = @hub.notebooks.new(created_by: @admin)
    notebook.apply({ title: "La greffe", description: "Greffer." }, pdf: pdf, author_ids: [ @one.id ], publish: true)
    notebook
  end

  # ── Propositions : le circuit éditorial ────────────────────────────────────

  test "un membre propose un SUJET, sans document : à son nom, relecteurs prévenus, suivi dans « Mes propositions »" do
    sign_in_portal(@two)
    get "/my/notebooks"
    assert_select "a[data-testid=notebooks-propose][href=?]", "/notebooks/propose"
    assert_select "[data-testid=notebooks-workshop]", 0 # pas de l'équipe
    get "/my/notebooks/propose"
    assert_response :success
    assert_select "[data-testid=notebook-proposal-form]"
    assert_select "[data-testid=notebook-proposal-form] input[type=file]", 0
    # Pas de typeahead @mention dans le portail (pas de session de l'app).
    assert_select "[data-testid=notebook-proposal-form] lexxy-prompt", 0

    assert_enqueued_emails admins_count do # aucune équipe désignée : les admins
      assert_difference -> { @hub.notebooks.count } do
        post "/my/notebooks/proposals", params: { notebook: { title: "Les haies fruitières",
                                                             description: "<div>Planter une <strong>haie</strong>.</div>" } }
      end
    end
    assert_redirected_to "/my/notebooks"
    notebook = @hub.notebooks.last
    assert_equal "topic_proposed", notebook.stage
    assert notebook.pending_proposal?
    assert_not notebook.pdf.attached?
    assert_equal @two, notebook.proposed_by
    assert_equal [ @two ], notebook.authors.to_a

    follow_redirect!
    assert_select "[data-testid=notebook-card]", 0 # pas en ligne
    assert_select "[data-testid=my-proposal]", 1
    assert_select "[data-testid=my-proposal-state]", text: /comité de relecture/
    assert_select "[data-testid=my-proposal-manuscript]", 0 # pas avant que le sujet soit validé

    assert_difference -> { @hub.notebooks.count }, -1 do
      delete "/my/notebooks/proposals/#{notebook.id}"
    end
  end

  test "un sujet sans titre revient avec l'erreur ; un autre membre ne retire pas ma proposition" do
    sign_in_portal(@two)
    assert_no_difference -> { Notebook.count } do
      post "/my/notebooks/proposals", params: { notebook: { title: " " } }
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=notebook-proposal-errors]"

    notebook = proposal!(member: @one)
    delete "/my/notebooks/proposals/#{notebook.id}"
    assert_response :not_found
    assert Notebook.exists?(notebook.id)
  end

  test "on ne propose que dans un hub où l'on adhère" do
    notebook = Notebook.propose(member: @two, hub: hubs(:catalunya), attributes: { title: "Ailleurs" })
    assert_not notebook.persisted?
    assert notebook.errors.added?(:base, :hub_not_enrolled)
  end

  test "le circuit complet : sujet validé, manuscrit, nouvelle version, validé, mis en forme, publié — chacun prévenu" do
    reviewer = team_member!("reviewer", name: "Patrick")
    designer = team_member!("designer", name: "Gaëlle")

    # La proposition va aux relecteurs désignés, plus aux admins.
    assert_enqueued_email_with NotebooksMailer, :editorial_team, args: ->(args) { args[1] == "topic_proposed" && args[2] == reviewer.email } do
      @notebook = proposal!
    end
    notebook = @notebook

    # Le relecteur ouvre l'atelier depuis les Carnets, voit le sujet et de quoi joindre l'auteur.
    sign_in_portal(reviewer)
    get "/my/notebooks"
    assert_select "a[data-testid=notebooks-workshop][href=?]", "/notebooks/workshop"
    get "/my/notebooks/workshop"
    assert_response :success
    assert_select "[data-testid=workshop-group-review] [data-testid=workshop-item][data-stage=topic_proposed]", 1
    assert_select "#notebook-#{notebook.id} [data-testid=workshop-author] a[href=?]", "mailto:#{@two.email}"

    assert_enqueued_email_with NotebooksMailer, :editorial_author, args: [ notebook, "topic_approved" ] do
      patch "/my/notebooks/workshop/#{notebook.id}/approve-topic", params: { note: "Belle idée, vas-y !" }
    end
    assert_redirected_to "/my/notebooks/workshop#notebook-#{notebook.id}"
    assert_equal "topic_approved", notebook.reload.stage
    assert_equal "Belle idée, vas-y !", notebook.review_note

    # Le graphiste n'a pas la main sur la relecture.
    sign_in_portal(designer)
    patch "/my/notebooks/workshop/#{notebook.id}/approve-manuscript"
    assert_equal "topic_approved", notebook.reload.stage

    # L'auteur revient, lit le mot du comité, envoie son manuscrit.
    sign_in_portal(@two)
    get "/my/notebooks"
    assert_select "[data-testid=my-proposal-note]", text: /Belle idée/
    assert_select "[data-testid=my-proposal-manuscript] input[type=file][name=manuscript]"
    assert_enqueued_email_with NotebooksMailer, :editorial_team, args: ->(args) { args[1] == "manuscript_submitted" && args[2] == reviewer.email } do
      patch "/my/notebooks/proposals/#{notebook.id}/manuscript", params: { manuscript: manuscript }
    end
    notebook.reload
    assert_equal "manuscript_submitted", notebook.stage
    assert_equal 1, notebook.manuscript_version
    assert notebook.manuscript.attached?

    # Le relecteur télécharge, demande une nouvelle version.
    sign_in_portal(reviewer)
    get "/my/notebooks/workshop/#{notebook.id}/manuscript"
    assert_response :success
    assert_match "attachment", response.headers["Content-Disposition"]
    assert_enqueued_email_with NotebooksMailer, :editorial_author, args: [ notebook, "changes_requested" ] do
      patch "/my/notebooks/workshop/#{notebook.id}/request-changes", params: { note: "Ajoute un schéma de plantation." }
    end
    assert_equal "changes_requested", notebook.reload.stage

    # La nouvelle version remplace la précédente.
    sign_in_portal(@two)
    old_blob = notebook.manuscript.blob
    patch "/my/notebooks/proposals/#{notebook.id}/manuscript", params: { manuscript: pdf }
    notebook.reload
    assert_equal 2, notebook.manuscript_version
    assert_not_equal old_blob.id, notebook.manuscript.blob.id
    assert_equal "application/pdf", notebook.manuscript.content_type

    # Validé : l'auteur et le graphiste sont prévenus.
    sign_in_portal(reviewer)
    assert_enqueued_email_with NotebooksMailer, :editorial_author, args: [ notebook, "manuscript_approved" ] do
      assert_enqueued_email_with NotebooksMailer, :editorial_team, args: ->(args) { args[1] == "in_design" && args[2] == designer.email } do
        patch "/my/notebooks/workshop/#{notebook.id}/approve-manuscript"
      end
    end
    assert_equal "in_design", notebook.reload.stage
    sign_in_portal(@two)
    get "/my/notebooks"
    assert_select "[data-testid=my-proposal-withdraw]", 0 # parti en mise en forme
    assert_select "[data-testid=my-proposal-manuscript]", 0

    # Le relecteur ne publie pas ; le graphiste dépose le carnet mis en forme et publie.
    sign_in_portal(reviewer)
    patch "/my/notebooks/workshop/#{notebook.id}/publish", params: { pdf: pdf }
    assert_not notebook.reload.published?
    sign_in_portal(designer)
    get "/my/notebooks/workshop"
    assert_select "[data-testid=workshop-group-design] #notebook-#{notebook.id} [data-testid=workshop-publish-file]"
    assert_enqueued_email_with NotebooksMailer, :proposal_published, args: [ notebook ] do
      patch "/my/notebooks/workshop/#{notebook.id}/publish", params: { pdf: pdf }
    end
    notebook.reload
    assert notebook.published?
    assert_equal "published", notebook.stage
    assert notebook.pdf.attached?
    assert_includes Notebook.visible_to(@one), notebook
  end

  test "le comité décline avec un mot : l'auteur le reçoit et le lit dans « Mes propositions »" do
    notebook = proposal!
    sign_in_portal(@one) # l'admin du hub tient les deux rôles
    assert_enqueued_email_with NotebooksMailer, :editorial_author, args: [ notebook, "declined" ] do
      patch "/my/notebooks/workshop/#{notebook.id}/decline", params: { note: "Trop proche de « La greffe »." }
    end
    notebook.reload
    assert notebook.declined?
    assert_equal "declined", notebook.stage
    assert_equal "Trop proche de « La greffe ».", notebook.decline_note

    mail = NotebooksMailer.editorial_author(notebook, "declined")
    assert_equal [ @two.email ], mail.to
    assert_match "Trop proche", mail.text_part.body.to_s

    sign_in_portal(@two)
    get "/my/notebooks"
    assert_select "[data-testid=my-proposal-note]", text: /Trop proche/
    assert_select "[data-testid=my-proposal-withdraw]", 0
  end

  test "l'atelier est fermé aux membres sans rôle, et aux propositions des autres hubs" do
    notebook = proposal!
    sign_in_portal(@two)
    get "/my/notebooks/workshop"
    assert_redirected_to "/my/notebooks"
    patch "/my/notebooks/workshop/#{notebook.id}/approve-topic"
    assert_equal "topic_proposed", notebook.reload.stage

    reviewer = team_member!("reviewer")
    elsewhere = Notebook.propose(member: @one, hub: hubs(:catalunya), attributes: { title: "Ailleurs" })
    sign_in_portal(reviewer)
    patch "/my/notebooks/workshop/#{elsewhere.id}/approve-topic"
    assert_response :not_found
    # Un geste sur une étape dépassée est refusé, sans casse.
    notebook.approve_topic!
    patch "/my/notebooks/workshop/#{notebook.id}/approve-topic"
    assert_redirected_to "/my/notebooks/workshop#notebook-#{notebook.id}"
    assert_equal "topic_approved", notebook.reload.stage
  end

  test "un manuscrit d'un type inconnu est refusé ; pas d'envoi avant que le sujet soit validé" do
    notebook = proposal!
    sign_in_portal(@two)
    patch "/my/notebooks/proposals/#{notebook.id}/manuscript", params: { manuscript: manuscript }
    assert_not notebook.reload.manuscript.attached?
    notebook.approve_topic!
    patch "/my/notebooks/proposals/#{notebook.id}/manuscript", params: { manuscript: fixture_file_upload("avatar.png", "image/png") }
    assert_equal "topic_approved", notebook.reload.stage
    assert_equal 0, notebook.manuscript_version
  end

  test "les admins désignent l'équipe éditoriale dans les Réglages ; les emails vont à elle" do
    patrick = team_member!("reviewer", name: "Patrick")
    NotebookTeamMember.where(hub: @hub).delete_all
    sign_in_admin
    patch hub_settings_notebook_team_path, params: { reviewer_ids: [ "", patrick.id, @one.id ], designer_ids: [ "", @one.id ] }
    assert_redirected_to hub_settings_notebook_team_path
    assert_equal [ @one, patrick ].map(&:id).sort, NotebookTeamMember.members_for(@hub, "reviewer").pluck(:id).sort
    assert_equal [ @one.id ], NotebookTeamMember.members_for(@hub, "designer").pluck(:id)
    assert_equal [ @one.email, patrick.email ].sort, NotebookTeamMember.recipients(@hub, "reviewer").map(&:first).sort

    # Un membre d'un autre hub n'entre pas dans l'équipe.
    stranger = Member.create!(email: "ailleurs@example.com", name: "Ailleurs", locale: "fr")
    patch hub_settings_notebook_team_path, params: { reviewer_ids: [ "", stranger.id ] }
    assert_empty NotebookTeamMember.members_for(@hub, "reviewer")
    assert_equal [ @one.id ], NotebookTeamMember.members_for(@hub, "designer").pluck(:id) # intouché
  end

  test "les emails du circuit disent quoi faire" do
    notebook = proposal!
    team = NotebooksMailer.editorial_team(notebook, "topic_proposed", @admin.email_address, "Admin")
    assert_equal [ @admin.email_address ], team.to
    assert_match "Les haies fruitières", team.subject
    assert_match "Two", team.text_part.body.to_s
    assert_match "/notebooks/workshop", team.html_part.body.to_s
    notebook.approve_topic!("Vas-y")
    author = NotebooksMailer.editorial_author(notebook, "topic_approved")
    assert_equal [ @two.email ], author.to
    assert_match "Vas-y", author.text_part.body.to_s
    assert_match "/notebooks", author.text_part.body.to_s
  end

  test "l'admin ne publie pas depuis les Réglages une proposition sans carnet mis en forme" do
    notebook = proposal!
    sign_in_admin
    patch publish_hub_settings_notebook_path(notebook)
    assert_redirected_to hub_settings_notebooks_path
    assert_not notebook.reload.published?
  end

  test "la tuile des Réglages compte les propositions en cours" do
    proposal!
    sign_in_admin
    get hub_settings_root_path(ancienne: 1)
    assert_select "[data-testid=hub-settings-notebooks-link]", text: /1 proposition/
  end

  test "la migration de données range les anciennes propositions dans le circuit" do
    notebook = proposal!
    assert_includes Notebook::Editorial::STAGES, notebook.stage
    assert notebook.withdrawable?
    assert_equal :reviewer, notebook.next_actor
  end

  # ── Demandes de sujets ─────────────────────────────────────────────────────

  test "un membre demande un sujet (il vote d'office), un autre vote, les plus votées montent" do
    sign_in_portal(@one)
    post "/my/notebooks/requests", params: { notebook_request: { hub_id: @hub.id, title: "Les champignons du jardin-forêt" } }
    assert_redirected_to "/my/notebooks/requests"
    first = NotebookRequest.find_by!(title: "Les champignons du jardin-forêt")
    assert_equal 1, first.votes_count

    sign_in_portal(@two)
    post "/my/notebooks/requests", params: { notebook_request: { title: "Tailler un jeune fruitier",
                                                             description: "<div>Les trois premières années.</div>" } }
    second = NotebookRequest.find_by!(title: "Tailler un jeune fruitier")
    post "/my/notebooks/requests/#{first.id}/vote"
    assert_redirected_to "/my/notebooks/requests#demande-#{first.id}"
    assert_equal 2, first.votes_count
    post "/my/notebooks/requests/#{first.id}/vote" # deux fois : un seul vote
    assert_equal 2, first.reload.votes_count

    get "/my/notebooks/requests"
    assert_response :success
    titles = css_select("[data-testid=notebook-request-title]").map(&:text)
    assert_equal [ first.title, second.title ], titles
    assert_select "#demande-#{first.id} [data-testid=notebook-request-votes]", text: "2"
    assert_select "#demande-#{first.id} button[aria-pressed=true]"

    delete "/my/notebooks/requests/#{first.id}/vote"
    assert_equal 1, first.reload.votes_count
  end

  test "on ne retire sa demande que tant que personne d'autre n'a voté" do
    request = NotebookRequest.create!(hub: @hub, member: @one, title: "Les mares")
    request.vote!(@two)
    sign_in_portal(@one)
    delete "/my/notebooks/requests/#{request.id}"
    assert NotebookRequest.exists?(request.id)

    request.unvote!(@two)
    delete "/my/notebooks/requests/#{request.id}"
    assert_not NotebookRequest.exists?(request.id)
  end

  test "un sujet vide est refusé ; les demandes d'un autre hub sont invisibles" do
    sign_in_portal(@two)
    post "/my/notebooks/requests", params: { notebook_request: { title: " " } }
    assert_response :unprocessable_entity
    assert_select "[data-testid=notebook-request-errors]"

    elsewhere = NotebookRequest.create!(hub: hubs(:catalunya), title: "Ailleurs")
    get "/my/notebooks/requests"
    assert_no_match "Ailleurs", response.body
    post "/my/notebooks/requests/#{elsewhere.id}/vote"
    assert_response :not_found
  end

  test "l'admin marque une demande réalisée par un carnet en ligne ; les membres la voient avec son lien" do
    notebook = published_notebook!
    request = NotebookRequest.create!(hub: @hub, member: @two, title: "La greffe en fente")
    sign_in_admin
    patch fulfill_hub_settings_notebook_request_path(request), params: { notebook_id: notebook.id }
    assert request.reload.fulfilled?
    assert_equal notebook, request.notebook

    sign_in_portal(@two)
    get "/my/notebooks/requests"
    assert_select "[data-testid=notebook-requests-fulfilled] a[href=?]", "/notebooks/#{notebook.id}"
    # Une demande résolue ne prend plus de votes.
    post "/my/notebooks/requests/#{request.id}/vote"
    assert_equal 1, request.reload.votes_count
  end

  test "l'admin clôt et rouvre une demande, refuse un carnet hors ligne, la supprime" do
    draft = proposal!
    request = NotebookRequest.create!(hub: @hub, member: @two, title: "Les mares")
    sign_in_admin
    patch fulfill_hub_settings_notebook_request_path(request), params: { notebook_id: draft.id }
    assert request.reload.open?
    patch close_hub_settings_notebook_request_path(request)
    assert request.reload.closed?
    patch reopen_hub_settings_notebook_request_path(request)
    assert request.reload.open?
    assert_difference -> { NotebookRequestVote.count }, -1 do
      delete hub_settings_notebook_request_path(request)
    end
    assert_not NotebookRequest.exists?(request.id)
  end

  test "un admin qui regarde à la place d'un membre ne propose ni ne vote en son nom" do
    request = NotebookRequest.create!(hub: @hub, member: @one, title: "Les mares")
    InterfaceGrant.create!(user: @admin, interface: "contacto", hub: @hub)
    contact = @hub.contacts.create!(kind: "person", first_name: "Two", last_name: "Membre", email: "two-contact@example.com", member: @two)
    sign_in_as @admin
    post switch_hub_path(@hub)
    post impersonate_contacto_contact_path(contact)
    get "/my/auth/verify", params: { token: Rack::Utils.parse_query(URI(response.location).query)["token"] }

    post "/my/notebooks/requests/#{request.id}/vote"
    assert_equal 1, request.reload.votes_count
    assert_no_difference -> { Notebook.count } do
      post "/my/notebooks/proposals", params: { notebook: { title: "À sa place" } }
    end
    follow_redirect!
    assert_match I18n.t("carnets.impersonation_refused"), CGI.unescapeHTML(response.body)
  end

  # ── API ────────────────────────────────────────────────────────────────────

  test "l'API mène le circuit et l'équipe, et sert les demandes avec leurs votants" do
    notebook = proposal!
    get "/api/v1/hub_settings/notebooks", headers: bearer(@admin)
    row = json["notebooks"].find { _1["id"] == notebook.id }
    assert_equal({ "id" => @two.id, "name" => "Two" }, row["proposed_by"])
    assert_equal "topic_proposed", row["stage"]

    patch "/api/v1/hub_settings/notebooks/#{notebook.id}/step", params: { step: "approve_topic", note: "Go" }, headers: bearer(@admin)
    assert_response :success
    assert_equal "topic_approved", json.dig("notebook", "stage")
    assert_equal "Go", json.dig("notebook", "review_note")
    patch "/api/v1/hub_settings/notebooks/#{notebook.id}/step", params: { step: "approve_manuscript" }, headers: bearer(@admin)
    assert_response :unprocessable_content
    assert_equal "wrong_stage", json.dig("error", "code")
    patch "/api/v1/hub_settings/notebooks/#{notebook.id}/step", params: { step: "destroy" }, headers: bearer(@admin)
    assert_response :unprocessable_content

    patch "/api/v1/hub_settings/notebooks/#{notebook.id}/decline", params: { decline_note: "Pas maintenant" }, headers: bearer(@admin)
    assert_response :success
    assert_equal "declined", json.dig("notebook", "stage")
    assert_equal "Pas maintenant", json.dig("notebook", "decline_note")

    patch "/api/v1/hub_settings/notebook_team", params: { reviewer_ids: [ @two.id ] }, headers: bearer(@admin), as: :json
    assert_response :success
    assert_equal [ @two.id ], json.dig("notebook_team", "reviewers").map { _1["id"] }
    get "/api/v1/hub_settings/notebook_team", headers: bearer(@admin)
    assert_equal [], json.dig("notebook_team", "designers")

    online = published_notebook!
    request = NotebookRequest.create!(hub: @hub, member: @two, title: "Les mares")
    request.vote!(@one)
    get "/api/v1/hub_settings/notebook_requests", headers: bearer(@admin)
    assert_response :success
    assert_equal 2, json["notebook_requests"].find { _1["id"] == request.id }["votes"]
    get "/api/v1/hub_settings/notebook_requests/#{request.id}", headers: bearer(@admin)
    assert_equal 2, json.dig("notebook_request", "voters").size

    patch "/api/v1/hub_settings/notebook_requests/#{request.id}/fulfill", params: { notebook_id: notebook.id }, headers: bearer(@admin)
    assert_response :unprocessable_content
    patch "/api/v1/hub_settings/notebook_requests/#{request.id}/fulfill", params: { notebook_id: online.id }, headers: bearer(@admin)
    assert_equal "fulfilled", json.dig("notebook_request", "status")
    assert_equal online.id, json.dig("notebook_request", "notebook", "id")
    patch "/api/v1/hub_settings/notebook_requests/#{request.id}/close", headers: bearer(@admin)
    assert_equal "closed", json.dig("notebook_request", "status")
    delete "/api/v1/hub_settings/notebook_requests/#{request.id}", headers: bearer(@admin)
    assert_response :no_content

    get "/api/v1/hub_settings/notebook_requests", headers: bearer(users(:two))
    assert_response :forbidden
    get "/api/v1/hub_settings/notebook_team", headers: bearer(users(:two))
    assert_response :forbidden
  end
end
