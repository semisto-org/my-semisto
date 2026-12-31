require "test_helper"

# Les nouvelles du mois par e-mail (Michael, 2026-10-20) — publier une nouvelle
# dans le fil du QG en envoie une copie à TOUS les membres du hub, une seule fois.
class MonthlyNewsDeliveryTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    Membership.find_or_create_by!(user: @me, hub: @hub) { |m| m.role = "admin" }
    @qg = @hub.ensure_hq!(@me)
    @board = (@qg.tools.find_by(kind: "message_board") ||
              @qg.install_tool!(kind: "message_board", name: "Fil", creator: @me)).root_recording
    @news = MessageCategory.find_by(bucket: @qg, name: "Nouvelles du mois") ||
                 MessageCategory.append(@qg, { name: "Nouvelles du mois" }, by: MessageCategory::SYSTEME)
    @announcement = MessageCategory.find_by(bucket: @qg, name: "Annonce") || MessageCategory.append(@qg, { name: "Annonce" }, by: MessageCategory::SYSTEME)

    @hub.member_enrollments.destroy_all
    @alice = MemberEnrollment.enroll!(hub: @hub, email: "alice-nouvelles@example.org", name: "Alice", membership_type: "adherent").member
    @bruno = MemberEnrollment.enroll!(hub: @hub, email: "bruno-nouvelles@example.org", name: "Bruno", membership_type: "effectif").member
    MemberEnrollment.enroll!(hub: @hub, email: "anonymized-99@anonymised.invalid", name: "Parti", membership_type: "adherent")
    MemberEnrollment.enroll!(hub: hubs(:catalunya), email: "chloe-nouvelles@example.org", name: "Chloé", membership_type: "adherent")
  end

  def publish(category, titre: "Octobre en forêt", corps: "<p>Les plantations commencent.</p>")
    Message.post!(@board, creator: @me, title: titre, body: corps, category_id: category.id, notify: "none")
  end

  def destinataires
    ActionMailer::Base.deliveries.flat_map(&:to).sort
  end

  test "publier une nouvelle du mois l'envoie à chaque membre du hub, une fois" do
    perform_enqueued_jobs { publish(@news) }

    assert_equal %w[alice-nouvelles@example.org bruno-nouvelles@example.org], destinataires
    mail = ActionMailer::Base.deliveries.first
    assert_equal "Les nouvelles de Semisto : Octobre en forêt", mail.subject
    assert_nil mail.bcc
    assert_includes mail.html_part.body.to_s, "Les plantations commencent."
    assert_includes mail.text_part.body.to_s, "/news/"
  end

  test "le job ne part qu'APRÈS le commit de la transaction qui publie : un worker ne le prend pas avant" do
    # `envoyer!` s'appelle dans la transaction de `Message.post!` ; la file (Solid Queue) est une
    # autre base : un job parti avant le commit ne trouve pas la nouvelle, rend sans rien envoyer,
    # et le verrou `members_emailed_at` étant posé, la nouvelle du mois ne partirait jamais.
    assert_equal true, MonthlyNewsDeliveryJob.enqueue_after_transaction_commit

    recording = nil
    ApplicationRecord.transaction do
      recording = publish(@news)
      assert_no_enqueued_jobs(only: MonthlyNewsDeliveryJob)
    end

    assert_enqueued_with(job: MonthlyNewsDeliveryJob, args: [ recording.id ])
    perform_enqueued_jobs(only: MonthlyNewsDeliveryJob)
    perform_enqueued_jobs
    assert_equal %w[alice-nouvelles@example.org bruno-nouvelles@example.org], destinataires
  end

  test "une transaction annulée n'envoie rien" do
    assert_no_enqueued_jobs(only: MonthlyNewsDeliveryJob) do
      ApplicationRecord.transaction do
        publish(@news)
        raise ActiveRecord::Rollback
      end
    end
  end

  test "corriger une nouvelle déjà envoyée ne la renvoie pas" do
    recording = perform_enqueued_jobs { publish(@news) }
    ActionMailer::Base.deliveries.clear

    perform_enqueued_jobs do
      recording.recordable.revised!(actor: @me, attrs: { body: "<p>Corrigé.</p>", message_category_id: @news.id })
    end
    assert_empty ActionMailer::Base.deliveries
  end

  test "un message d'une autre catégorie ne part pas, sauf s'il devient une nouvelle du mois" do
    recording = perform_enqueued_jobs { publish(@announcement) }
    assert_empty ActionMailer::Base.deliveries

    perform_enqueued_jobs do
      recording.recordable.revised!(actor: @me, attrs: { message_category_id: @news.id })
    end
    assert_equal 2, ActionMailer::Base.deliveries.size
  end

  test "un message d'un projet ordinaire, même nommé ainsi, ne part pas" do
    project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @me)
    board = project.install_tool!(kind: "message_board", name: "Fil", creator: @me).root_recording
    cat = MessageCategory.append(project, { name: "Nouvelles du mois" }, by: MessageCategory::SYSTEME)
    perform_enqueued_jobs do
      Message.post!(board, creator: @me, title: "Interne", body: "<p>x</p>", category_id: cat.id, notify: "none")
    end
    assert_empty ActionMailer::Base.deliveries
  end

  test "une nouvelle mise à la corbeille avant le départ ne part plus" do
    recording = publish(@news)
    recording.update!(status: "trashed")
    perform_enqueued_jobs
    assert_empty ActionMailer::Base.deliveries
  end

  test "les images du corps pointent vers une adresse absolue" do
    html = MembershipMailer.new.send(:absolute_body, %(<p><img src="/rails/active_storage/x.png"><a href="/rails/y">f</a><a href="https://semisto.org">s</a></p>))
    base = MySemisto::Routing.app_base_url
    assert_includes html, %(src="#{base}/rails/active_storage/x.png")
    assert_includes html, %(href="#{base}/rails/y")
    assert_includes html, %(href="https://semisto.org")
  end

  test "déménager les nouvelles du QG vers la section Discussions ne renvoie pas d'e-mail" do
    new = perform_enqueued_jobs { publish(@news) }
    other = publish(@announcement, titre: "Autre chose")
    ActionMailer::Base.deliveries.clear
    # Celui qui déménage écrit dans la section : membre actif du collectif.
    @me.update!(member: MemberEnrollment.enroll!(hub: @hub, email: "moi-nouvelles@example.org", name: "Moi", membership_type: "effectif").member)

    move = MySemisto::NewsMove.new(@hub, actor: @me)
    assert_equal [ new.id ], move.a_deplacer.pluck(:id)
    perform_enqueued_jobs { move.deplacer! }

    assert_equal "Library", new.reload.bucket_type
    assert_equal "Project", other.reload.bucket_type
    assert_equal "Nouvelles du mois", new.recordable.reload.message_category.name
    assert_empty ActionMailer::Base.deliveries
    assert_equal new.id, MySemisto::MonthlyNews.new(@alice).latest_for(@hub)&.id
    assert_empty move.a_deplacer
  end
end
