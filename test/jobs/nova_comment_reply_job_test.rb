require "test_helper"

# ISC-615 — citer Nova dans un commentaire de la spine la convoque, comme au
# Chat : déclencheur au MODÈLE (comment! — UI, API et mailboxes confondus),
# garde anti-boucle, réponse signée Nova en commentaire sur le MÊME recording.
class NovaCommentReplyJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "Design Labs", kind: "design", creator: @user)
    @project.project_memberships.find_or_create_by!(user: User.nova)
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Liste")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: list,
                               recordable: Todo.new, title: "Conditions générales de vente")
  end

  # Override NovaBrain.respond for the block (no network), restoring it after.
  def with_nova_respond(impl)
    original = NovaBrain.method(:respond)
    NovaBrain.define_singleton_method(:respond, impl)
    yield
  ensure
    NovaBrain.define_singleton_method(:respond, original)
  end

  test "citer @nova dans un commentaire spine enfile le job" do
    assert_enqueued_with(job: NovaCommentReplyJob) do
      @todo.comment!(creator: @user, body: "<p>@nova peux-tu rédiger un draft ?</p>")
    end
  end

  test "la mention résolue convoque aussi, même sans @nova en texte" do
    assert_enqueued_with(job: NovaCommentReplyJob) do
      @todo.comment!(creator: @user, body: "<p>tu peux t'en charger ?</p>", mentioned: [ User.nova ])
    end
  end

  test "un commentaire sans mention de Nova ne la convoque pas" do
    assert_no_enqueued_jobs(only: NovaCommentReplyJob) do
      @todo.comment!(creator: @user, body: "<p>on avance ici, @novak est prévenu</p>")
    end
  end

  test "Nova ne se convoque jamais elle-même (garde anti-boucle)" do
    assert_no_enqueued_jobs(only: NovaCommentReplyJob) do
      @todo.comment!(creator: User.nova, body: "<p>je cite @nova dans ma propre réponse</p>")
    end
  end

  test "le job fait répondre Nova en commentaire sur le recording parent" do
    comment = @todo.comment!(creator: @user, body: "<p>@nova une idée ?</p>")
    assert_difference -> { @todo.comments.where(creator_id: User.nova.id).count }, 1 do
      NovaCommentReplyJob.perform_now(comment.id)
    end
  end

  test "le job donne à Nova le sujet, le fil et le déclencheur — et pose sa réponse en HTML" do
    comment = @todo.comment!(creator: @user, body: "<p>@nova rédige un draft de CGV</p>")
    captured = {}
    impl = ->(prompt:, context: "", **kwargs) { captured.merge!(prompt: prompt, context: context, **kwargs); "Réponse **ferme**." }
    with_nova_respond(impl) { NovaCommentReplyJob.perform_now(comment.id) }

    assert_includes captured[:context], "Conditions générales de vente"
    assert_includes captured[:prompt], "rédige un draft de CGV"
    assert_equal @user, captured[:triggered_by] # ISC-106 — le coût suit le déclencheur
    assert_equal @project, captured[:project]

    reply = @todo.comments.where(creator_id: User.nova.id).order(:created_at).last
    assert_includes reply.recordable.body.to_s, "<strong>ferme</strong>"
  end

  # #840 — le chemin complet d'une image jointe à un commentaire : l'embed
  # ActionText doit ressortir en BLOC IMAGE dans ce que reçoit le modèle. C'est
  # ce commentaire-là (un logo joint à une mention) qui échouait en prod.
  test "une image jointe au commentaire arrive à Nova en bloc image" do
    require "vips"
    image = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new(Vips::Image.black(2400, 1000).write_to_buffer(".png")),
      filename: "logo.png", content_type: "image/png")
    body = ActionText::Content.new("<p>@nova que vois-tu sur ce logo ?</p>").append_attachables(image)
    comment = @todo.comment!(creator: @user, body: body)

    captured = {}
    with_nova_respond(->(**kwargs) { captured.merge!(kwargs); "un logo vert." }) do
      NovaCommentReplyJob.perform_now(comment.id)
    end

    blocks = NovaFiles.blocks_for(captured[:files])
    image_block = blocks.find { |b| b[:type] == "image" }
    assert image_block, "le modèle doit recevoir un bloc image, pas une note d'échec : #{blocks.inspect}"
    assert_equal "image/png", image_block[:source][:media_type]
    assert Base64.strict_decode64(image_block[:source][:data]).present?
  end

  # ── #753 — Nova SUIT le fil où elle a été activée ──────────────────────
  #
  # Observé en prod (/todos/8075) : Michael tagge Nova, elle fait le travail et
  # répond ; il répond à son tour sans la re-tagger → plus rien. Les gens
  # oublieront systématiquement de re-tagger ; une conversation engagée doit
  # pouvoir continuer.
  #
  # « Activée » = une IA est ABONNÉE au recording. Aucun état neuf : `comment!`
  # abonne les mentionnés ET l'auteur, donc la réponse de Nova l'abonne.

  test "un commentaire humain SANS mention convoque Nova si elle est abonnée au fil" do
    @todo.subscribe!(User.nova)
    assert_enqueued_jobs 1, only: NovaCommentReplyJob do
      @todo.comment!(creator: @user, body: "<p>oui, ça me va</p>")
    end
    job = enqueued_jobs.find { |j| j["job_class"] == "NovaCommentReplyJob" }
    assert_equal true, job["arguments"].last["follow_up"], "le job doit savoir que c'est un SUIVI"
  end

  test "la réponse de Nova l'abonne — c'est ce qui active le fil sans état neuf" do
    @todo.comment!(creator: User.nova, body: "<p>voici le draft</p>")
    assert @todo.subscribed?(User.nova)
  end

  test "sans IA abonnée, un commentaire sans mention ne convoque toujours rien" do
    assert_no_enqueued_jobs(only: NovaCommentReplyJob) do
      @todo.comment!(creator: @user, body: "<p>on avance ici</p>")
    end
  end

  test "la garde anti-boucle tient même sur un fil suivi" do
    @todo.subscribe!(User.nova)
    assert_no_enqueued_jobs(only: NovaCommentReplyJob) do
      @todo.comment!(creator: User.nova, body: "<p>je continue toute seule</p>")
    end
  end

  test "une mention explicite reste une mention, pas un suivi" do
    @todo.subscribe!(User.nova)
    @todo.comment!(creator: @user, body: "<p>@nova une idée ?</p>")
    job = enqueued_jobs.find { |j| j["job_class"] == "NovaCommentReplyJob" }
    assert_equal false, job["arguments"].last["follow_up"],
      "interpellée directement, elle répond — elle n'a pas à juger si ça la concerne"
  end

  # ── #753 — le SILENCE ──────────────────────────────────────────────────

  test "sur un suivi, la sentinelle fait que Nova ne poste RIEN" do
    comment = @todo.comment!(creator: @user, body: "<p>merci !</p>")
    with_nova_respond(->(**_kwargs) { NovaBrain::SILENCE }) do
      assert_no_difference -> { @todo.comments.where(creator_id: User.nova.id).count } do
        NovaCommentReplyJob.perform_now(comment.id, follow_up: true)
      end
    end
  end

  test "la sentinelle n'apparaît JAMAIS dans un commentaire, même ponctuée" do
    comment = @todo.comment!(creator: @user, body: "<p>merci !</p>")
    with_nova_respond(->(**_kwargs) { "  #{NovaBrain::SILENCE} . " }) do
      NovaCommentReplyJob.perform_now(comment.id, follow_up: true)
    end
    assert_no_match(/SILENCE/, @todo.comments.map { |c| c.recordable.body.to_s }.join(" "))
  end

  test "sur un suivi, une vraie réponse est postée normalement" do
    comment = @todo.comment!(creator: @user, body: "<p>et pour la TVA ?</p>")
    with_nova_respond(->(**_kwargs) { "21 % en Belgique." }) do
      assert_difference -> { @todo.comments.where(creator_id: User.nova.id).count }, 1 do
        NovaCommentReplyJob.perform_now(comment.id, follow_up: true)
      end
    end
  end

  test "le cadrage donné au modèle DIT que le message ne lui est pas forcément adressé" do
    comment = @todo.comment!(creator: @user, body: "<p>ok pour moi</p>")
    captured = {}
    with_nova_respond(->(**kwargs) { captured.merge!(kwargs); "…" }) do
      NovaCommentReplyJob.perform_now(comment.id, follow_up: true)
    end
    assert_equal false, captured[:addressed],
      "« Réponds au dernier message qui te mentionne » serait un cadrage FAUX ici"

    captured.clear
    with_nova_respond(->(**kwargs) { captured.merge!(kwargs); "…" }) do
      NovaCommentReplyJob.perform_now(comment.id)
    end
    assert_equal true, captured[:addressed]
  end
end
