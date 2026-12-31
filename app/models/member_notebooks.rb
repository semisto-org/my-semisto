# v2 : les carnets de l'Espace Membre, comme l'écran My Semisto
# `MySemisto::NotebooksController` (index et liseuse) : les carnets en ligne des
# hubs où le membre adhère, ses propositions dans le circuit éditorial, et le
# merci aux auteurs au bas de la liseuse.
#
# Aucune règle n'est réécrite ici : ce que voit le membre est `Notebook.visible_to`,
# le merci est `NotebookThank`, les phrases sont les clés `notebooks.*` de la v1.
# Les octets du PDF et la couverture restent servis par le portail
# (`/my/notebooks/:id/read` et `/cover`) : la liseuse les lit avec le cookie de
# session, et une navigation directe vers le PDF ramène à la liseuse.
# Proposer un sujet, envoyer son document et retirer sa proposition passent
# par `Api::V1::MyNotebookProposalsController` ; les sujets demandés et
# l'atelier ont leurs écrans (`NotebookRequests`, `NotebookWorkshop`).
class MemberNotebooks
  # Les quatre étapes d'une proposition, et celle qu'elle a atteinte (vue `_proposal`).
  STEPS = %w[topic manuscript design online].freeze
  REACHED = { "topic_proposed" => 0, "topic_approved" => 1, "manuscript_submitted" => 1, "changes_requested" => 1,
               "in_design" => 2, "published" => 3 }.freeze

  attr_reader :member

  def initialize(user, impersonation: false)
    @user = MemberActor.user_of(user)
    @member = MemberActor.of(user)
    @impersonation = impersonation
  end

  def missing_record? = member.nil?

  # Réservé aux membres de l'association (`require_asbl_member!`), sauf en prise d'identité.
  def allowed_member? = @impersonation || member.asbl_member?

  def impersonation? = @impersonation

  def notebook(id) = Notebook.visible_to(member).find_by(id: id)

  # Les hubs associatifs où le membre adhère : là où il peut proposer un
  # carnet ou demander un sujet (`set_hubs` des écrans v1).
  def hubs = Hub.where(id: member.member_enrollments.select(:hub_id)).order(:name)

  def hubs_json = hubs.map { { id: _1.id, name: _1.name } }

  # Une de MES propositions, dans le circuit éditorial.
  def member_proposal(id) = Notebook.proposed_by_member(member).find_by(id: id)

  def as_json(*)
    notebooks = Notebook.visible_to(member).recent_first.includes(:authors, :rich_text_description).with_attached_pdf.to_a
    proposals = Notebook.proposed_by_member(member).drafts.limit(20).to_a
    workshop = NotebookTeamMember.workshop_hub_ids(member)
    {
      # « Gérer les carnets » : un admin d'un de ses hubs, hors prise d'identité.
      manage: !impersonation? && @user&.memberships&.where(role: "admin")&.exists? == true,
      workshop: workshop.any? ? Notebook.where(hub_id: workshop).in_stage(Notebook::Editorial::REVIEW_STAGES + Notebook::Editorial::DESIGN_STAGES).count : nil,
      open_requests: NotebookRequest.visible_to(member).unresolved.count,
      hubs: hubs_json,
      notebooks: notebooks.map { card(_1) },
      proposals: proposals.map { proposal(_1) }
    }
  end

  # La liseuse : le carnet, l'adresse du PDF, et le pied « Remercier ».
  def reader(notebook)
    card(notebook).merge(document_url: "/my/notebooks/#{notebook.id}/read", thanks: thanks(notebook))
  end

  # Chaque ouverture de la liseuse compte une lecture, pas en prise d'identité.
  def read!(notebook)
    notebook.record_read!(member) unless impersonation?
  end

  private

  def card(notebook)
    {
      id: notebook.id,
      title: notebook.title,
      authors: notebook.authors.any? ? I18n.t("carnets.by", names: notebook.author_names.to_sentence) : nil,
      online: I18n.t("carnets.portal.published_on", date: I18n.l(notebook.published_at.to_date, format: :long)),
      description_html: ActionController::Base.helpers.sanitize(notebook.description&.body&.to_html.to_s),
      cover: notebook.cover_available? ? "/my/notebooks/#{notebook.id}/cover" : nil
    }
  end

  def proposal(notebook)
    note = notebook.declined? ? notebook.decline_note : notebook.review_note
    {
      id: notebook.id,
      title: notebook.title,
      step: notebook.stage,
      state: I18n.t("carnets.proposals.state.#{notebook.stage}",
                   date: I18n.l((notebook.stage_changed_at || notebook.created_at).to_date, format: :long), version: notebook.manuscript_version),
      steps: REACHED[notebook.stage] && STEPS.map { I18n.t("carnets.proposals.steps.#{_1}") },
      reached: REACHED[notebook.stage],
      word: note.presence,
      # Les gestes de l'auteur (vue `_proposal`) : retirer tant que ce n'est pas
      # parti en mise en forme, (r)envoyer son document une fois le sujet validé.
      remove: notebook.withdrawable?,
      sending: notebook.accepts_manuscript? ? sending(notebook) : nil
    }
  end

  def sending(notebook)
    {
      button: I18n.t(notebook.manuscript_version.zero? ? "carnets.proposals.send_manuscript" : "carnets.proposals.send_new_version"),
      help: I18n.t("carnets.proposals.manuscript_hint"),
      accept: Notebook::Editorial::MANUSCRIPT_ACCEPT
    }
  end

  # Ce que dit le pied de la liseuse, comme `set_thanks` et la vue v1.
  #   etat : sans_auteur (rien à montrer : je suis le seul auteur, ou personne),
  #          fait, sans_portefeuille, indisponible, ouvert.
  def thanks(notebook)
    other = notebook.authors.reject { _1.id == member.id }
    # Comme la v1 (`unless @thank_authors.nil?`) : sans co-auteur à remercier, pas de pied du tout, compteur compris.
    return { state: "sans_auteur", account: nil } if other.empty?

    number = notebook.thanks.count
    account = number.positive? ? I18n.t("carnets.thanks.count", count: number) : nil

    first_names = ->(members) { members.map { NotebookThank.first_name(_1) }.to_sentence }
    done = notebook.thanks.find_by(member: member)
    amount = Semos.amount(NotebookThank::AMOUNT_CENTS)
    base = { account: account }
    if done
      base.merge(state: "fait", text: I18n.t("carnets.thanks.done", names: first_names.(other), amount: Semos.amount(done.amount_cents)))
    elsif !SemosAccount.wallet_of(member)&.active?
      base.merge(state: "sans_portefeuille", text: I18n.t("carnets.thanks.no_wallet", names: first_names.(other)),
                 wallet_card: I18n.t("carnets.thanks.open_wallet"))
    elsif (recipients = NotebookThank.recipients(notebook, member)).empty?
      base.merge(state: "indisponible", text: I18n.t("carnets.thanks.unavailable"))
    else
      names = first_names.(recipients)
      base.merge(state: "ouvert", invitee: I18n.t("carnets.thanks.prompt"), button: I18n.t("carnets.thanks.button", names: names),
                 confirm: I18n.t("carnets.thanks.confirm", names: names, amount: amount), help: I18n.t("carnets.thanks.hint", amount: amount))
    end
  end
end
