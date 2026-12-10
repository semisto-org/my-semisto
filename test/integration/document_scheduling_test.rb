require "test_helper"

# ISC-159 — programmer la publication d'un document. Le brouillon EST le document
# non publié : la programmation se pose sur lui, donc un document programmé reste
# modifiable et son annulation n'a rien à défaire.
class DocumentSchedulingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  # Le composeur d'un projet ordinaire est celui de l'app React (#294) : `Document.test.tsx` (« programmer : la
  # date est exigée ; une date passée se dit sur le champ ») et `api_my_project_documents_test` (brouillon et
  # programmation). Le composeur v1 reste servi pour une session Academy, où cette sonde le mesure.
  test "le composeur v1 d'une session Academy offre une date et un bouton Programmer" do
    session = session_academy!(hub: @hub, user: @user)
    coffre = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    get new_vault_document_path(coffre)
    assert_response :success
    assert_select "[data-testid='publish-at']", 1
    assert_select "[data-testid='schedule-publication']", 1
  end

  test "programmer crée un brouillon daté, sans publier tout de suite" do
    assert_no_difference -> { Document.count } do
      assert_difference -> { Draft.count }, 1 do
        post vault_documents_path(@vault),
             params: { document: { title: "Charte", body: "<div>Les règles</div>" },
                       commit_action: "schedule", publish_at: "2026-09-01T09:00", notify: "none" }
      end
    end

    draft = Draft.order(:id).last
    assert draft.scheduled?
    assert_equal "Charte", draft.title
    assert_equal @vault, draft.vault_recording
  end

  # Le piège maison : le conteneur de prod tourne en UTC. Une heure saisie
  # « 09:00 » doit être 9 h à Bruxelles, pas 9 h UTC (soit 11 h chez nous en été).
  test "l'heure choisie est celle du hub, pas celle du serveur" do
    assert_equal "Europe/Brussels", @hub.timezone

    Time.use_zone("UTC") do
      post vault_documents_path(@vault),
           params: { document: { title: "Charte", body: "<div>x</div>" },
                     commit_action: "schedule", publish_at: "2026-09-01T09:00" }
    end

    draft = Draft.order(:id).last
    brussels = draft.publish_at.in_time_zone("Europe/Brussels")
    assert_equal 9, brussels.hour, "9 h saisie doit rester 9 h à Bruxelles"
    assert_equal 7, draft.publish_at.utc.hour, "…soit 7 h UTC en heure d'été"
  end

  test "programmer sans date est refusé et le dit" do
    assert_no_difference -> { Draft.count } do
      post vault_documents_path(@vault),
           params: { document: { title: "Charte", body: "<div>x</div>" }, commit_action: "schedule", publish_at: "" }
    end
    assert_redirected_to new_vault_document_path(@vault)
  end

  # ── L'échéance ------------------------------------------------------------

  test "à l'échéance le document est publié et le brouillon disparaît" do
    draft = schedule!(publish_at: 1.hour.from_now)

    travel 2.hours do
      assert_difference -> { Document.count }, 1 do
        ScheduledDraftPublishJob.perform_now
      end
    end

    assert_not Draft.exists?(draft.id), "un brouillon publié n'a plus de raison d'exister"
    published = Recording.where(recordable_type: "Document").order(:id).last
    assert_equal "Charte", published.title
    assert_equal @vault, published.parent
    assert_equal @user, published.creator
  end

  test "une échéance à venir n'est pas publiée avant l'heure" do
    schedule!(publish_at: 3.hours.from_now)

    assert_no_difference -> { Document.count } do
      ScheduledDraftPublishJob.perform_now
    end
  end

  # Le mode de notification est figé À LA PROGRAMMATION : personne ne sera là
  # pour le choisir à l'échéance.
  test "le mode de notification choisi à la programmation est respecté" do
    other = User.create!(email_address: "prevenu@example.com", password: "password", full_name: "Prévenu")
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }
    @project.project_memberships.create!(user: other)

    draft = schedule!(publish_at: 1.hour.from_now, notify: "selected", notify_user_ids: [ other.id ])
    assert_equal "selected", draft.notify_mode

    travel 2.hours do
      assert_difference -> { Notification.count }, 1 do
        ScheduledDraftPublishJob.perform_now
      end
    end
    assert_equal other, Notification.order(:id).last.recipient
  end

  # ISC-148, déjà appris côté publication immédiate : sur un recording tout
  # juste composé, le seul abonné est son auteur — « prévenir les abonnés »
  # doit viser les abonnés DU PROJET, sinon ce mode ne prévient personne.
  test "le mode « abonnés » prévient les abonnés du projet, pas le seul auteur" do
    other = User.create!(email_address: "abonne@example.com", password: "password", full_name: "Abonné")
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }
    @project.project_memberships.create!(user: other)
    schedule!(publish_at: 1.hour.from_now, notify: "subscribers")

    travel 2.hours do
      assert_difference -> { Notification.count }, 1 do
        ScheduledDraftPublishJob.perform_now
      end
    end
    assert_equal other, Notification.order(:id).last.recipient
  end

  test "le mode « ne prévenir personne » ne prévient personne" do
    other = User.create!(email_address: "silence@example.com", password: "password", full_name: "Silence")
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }
    @project.project_memberships.create!(user: other)
    schedule!(publish_at: 1.hour.from_now, notify: "none")

    travel 2.hours do
      assert_no_difference -> { Notification.count } do
        ScheduledDraftPublishJob.perform_now
      end
    end
  end

  # ── Visible, modifiable, annulable ----------------------------------------

  test "un document programmé se voit comme tel, avec sa date" do
    schedule!(publish_at: 1.day.from_now)

    get drafts_path(v1: 1)
    assert_response :success
    assert_select "[data-testid='draft-scheduled']", 1
    assert_select "[data-testid='draft-unschedule']", 1
  end

  test "un document programmé reste modifiable avant publication" do
    draft = schedule!(publish_at: 1.day.from_now)

    draft.update!(title: "Charte v2")
    assert_equal "Charte v2", draft.reload.title
    assert draft.scheduled?, "le modifier ne doit pas défaire la programmation"
  end

  test "annuler la programmation rend le brouillon ordinaire" do
    draft = schedule!(publish_at: 1.day.from_now)

    patch unschedule_draft_path(draft)
    assert_redirected_to drafts_path
    assert_not draft.reload.scheduled?
    assert Draft.exists?(draft.id), "annuler ne supprime pas le brouillon"

    travel 2.days do
      assert_no_difference -> { Document.count } do
        ScheduledDraftPublishJob.perform_now
      end
    end
  end

  test "on ne peut pas annuler la programmation de quelqu'un d'autre" do
    draft = schedule!(publish_at: 1.day.from_now)
    other = User.create!(email_address: "autre@example.com", password: "password", full_name: "Autre")
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }

    delete session_path
    sign_in_as other
    post switch_hub_path(@hub)
    patch unschedule_draft_path(draft)
    assert_response :not_found
    assert draft.reload.scheduled?
  end

  # Un brouillon qui casse ne doit pas retenir les autres.
  test "un brouillon impubliable ne bloque pas les suivants" do
    broken = schedule!(publish_at: 1.hour.from_now)
    broken.update_columns(vault_recording_id: nil)
    schedule!(publish_at: 1.hour.from_now, title: "Bonne")

    travel 2.hours do
      assert_difference -> { Document.count }, 1 do
        ScheduledDraftPublishJob.perform_now
      end
    end
    assert_not broken.reload.scheduled?, "sa date est retirée pour ne pas le rejouer sans fin"
  end

  # Le bouton « Enregistrer le brouillon » n'a pas changé de sens.
  test "enregistrer un brouillon sans date ne programme rien" do
    post vault_documents_path(@vault),
         params: { document: { title: "Charte", body: "<div>x</div>" }, commit_action: "draft" }

    draft = Draft.order(:id).last
    assert_not draft.scheduled?
  end

  # ── ISC-47 — un brouillon programmé ne se publie JAMAIS si son auteur a
  # perdu l'accès au projet entre l'écriture et l'échéance. Sans cette garde,
  # un membre retiré continuait de publier en son nom dans un projet fermé.
  test "un brouillon programmé ne se publie pas si l'auteur a perdu l'accès" do
    # L'auteur est un MEMBRE ordinaire (users(:one) est admin du hub — un
    # admin garde accès à tout, la garde le laisserait passer à bon droit).
    membre = users(:two)
    @project.update!(access: "invite_only")
    @project.project_memberships.create!(user: membre)
    draft = schedule!(publish_at: 1.minute.ago, author: membre)
    @project.project_memberships.find_by(user: membre).destroy!

    assert_no_difference -> { Document.count } do
      ScheduledDraftPublishJob.perform_now
    end
    # Désarmé, pas détruit : le contenu appartient à son auteur.
    assert_nil draft.reload.publish_at
  end

  test "un brouillon programmé se publie normalement quand l'accès tient" do
    schedule!(publish_at: 1.minute.ago)
    assert_difference -> { Document.count }, 1 do
      ScheduledDraftPublishJob.perform_now
    end
  end

  private
    def schedule!(publish_at:, notify: "none", notify_user_ids: [], title: "Charte", author: @user)
      Draft.create!(hub: @hub, kind: "document", vault_recording: @vault, user: author,
                    title: title, body: "<div>Les règles</div>",
                    publish_at: publish_at, notify_mode: notify, notify_user_ids: notify_user_ids)
    end
end
