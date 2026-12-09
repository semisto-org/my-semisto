# v2 : les carnets de l'Espace Membre, comme l'écran My Semisto
# `MySemisto::CarnetsController` (index et liseuse) : les carnets en ligne des
# hubs où le membre adhère, ses propositions dans le circuit éditorial, et le
# merci aux auteurs au bas de la liseuse.
#
# Aucune règle n'est réécrite ici : ce que voit le membre est `Carnet.visible_to`,
# le merci est `CarnetThank`, les phrases sont les clés `carnets.*` de la v1.
# Les octets du PDF et la couverture restent servis par le portail
# (`/my/notebooks/:id/read` et `/cover`) : la liseuse les lit avec le cookie de
# session, et une navigation directe vers le PDF ramène à la liseuse.
# Proposer un sujet, envoyer son document et retirer sa proposition passent
# par `Api::V1::MyNotebookProposalsController` ; les sujets demandés et
# l'atelier ont leurs écrans (`DemandesDeCarnets`, `AtelierDesCarnets`).
class CarnetsMembre
  # Les quatre étapes d'une proposition, et celle qu'elle a atteinte (vue `_proposal`).
  ETAPES = %w[topic manuscript design online].freeze
  ATTEINTE = { "topic_proposed" => 0, "topic_approved" => 1, "manuscript_submitted" => 1, "changes_requested" => 1,
               "in_design" => 2, "published" => 3 }.freeze

  attr_reader :member

  def initialize(user, impersonation: false)
    @user = MemberActor.user_of(user)
    @member = MemberActor.of(user)
    @impersonation = impersonation
  end

  def introuvable? = member.nil?

  # Réservé aux membres de l'association (`require_asbl_member!`), sauf en prise d'identité.
  def autorise? = @impersonation || member.asbl_member?

  def impersonation? = @impersonation

  def carnet(id) = Carnet.visible_to(member).find_by(id: id)

  # Les hubs associatifs où le membre adhère : là où il peut proposer un
  # carnet ou demander un sujet (`set_hubs` des écrans v1).
  def hubs = Hub.where(id: member.member_enrollments.associatives.select(:hub_id)).order(:name)

  def hubs_json = hubs.map { { id: _1.id, nom: _1.name } }

  # Une de MES propositions, dans le circuit éditorial.
  def proposition_du_membre(id) = Carnet.proposed_by_member(member).find_by(id: id)

  def as_json(*)
    carnets = Carnet.visible_to(member).recent_first.includes(:authors, :rich_text_description).with_attached_pdf.to_a
    propositions = Carnet.proposed_by_member(member).drafts.limit(20).to_a
    atelier = CarnetTeamMember.workshop_hub_ids(member)
    {
      # « Gérer les carnets » : un admin d'un de ses hubs, hors prise d'identité.
      gerer: !impersonation? && @user&.memberships&.where(role: "admin")&.exists? == true,
      atelier: atelier.any? ? Carnet.where(hub_id: atelier).in_stage(Carnet::Editorial::REVIEW_STAGES + Carnet::Editorial::DESIGN_STAGES).count : nil,
      demandes_ouvertes: CarnetRequest.visible_to(member).unresolved.count,
      hubs: hubs_json,
      carnets: carnets.map { carte(_1) },
      propositions: propositions.map { proposition(_1) }
    }
  end

  # La liseuse : le carnet, l'adresse du PDF, et le pied « Remercier ».
  def liseuse(carnet)
    carte(carnet).merge(document_url: "/my/notebooks/#{carnet.id}/read", merci: merci(carnet))
  end

  # Chaque ouverture de la liseuse compte une lecture, pas en prise d'identité.
  def lire!(carnet)
    carnet.record_read!(member) unless impersonation?
  end

  private

  def carte(carnet)
    {
      id: carnet.id,
      titre: carnet.title,
      auteurs: carnet.authors.any? ? I18n.t("carnets.by", names: carnet.author_names.to_sentence) : nil,
      en_ligne: I18n.t("carnets.portal.published_on", date: I18n.l(carnet.published_at.to_date, format: :long)),
      description_html: ActionController::Base.helpers.sanitize(carnet.description&.body&.to_html.to_s),
      couverture: carnet.cover_available? ? "/my/notebooks/#{carnet.id}/cover" : nil
    }
  end

  def proposition(carnet)
    note = carnet.declined? ? carnet.decline_note : carnet.review_note
    {
      id: carnet.id,
      titre: carnet.title,
      etape: carnet.stage,
      etat: I18n.t("carnets.proposals.state.#{carnet.stage}",
                   date: I18n.l((carnet.stage_changed_at || carnet.created_at).to_date, format: :long), version: carnet.manuscript_version),
      etapes: ATTEINTE[carnet.stage] && ETAPES.map { I18n.t("carnets.proposals.steps.#{_1}") },
      atteinte: ATTEINTE[carnet.stage],
      mot: note.presence,
      # Les gestes de l'auteur (vue `_proposal`) : retirer tant que ce n'est pas
      # parti en mise en forme, (r)envoyer son document une fois le sujet validé.
      retirer: carnet.withdrawable?,
      envoi: carnet.accepts_manuscript? ? envoi(carnet) : nil
    }
  end

  def envoi(carnet)
    {
      bouton: I18n.t(carnet.manuscript_version.zero? ? "carnets.proposals.send_manuscript" : "carnets.proposals.send_new_version"),
      aide: I18n.t("carnets.proposals.manuscript_hint"),
      accept: Carnet::Editorial::MANUSCRIPT_ACCEPT
    }
  end

  # Ce que dit le pied de la liseuse, comme `set_thanks` et la vue v1.
  #   etat : sans_auteur (rien à montrer : je suis le seul auteur, ou personne),
  #          fait, sans_portefeuille, indisponible, ouvert.
  def merci(carnet)
    autres = carnet.authors.reject { _1.id == member.id }
    # Comme la v1 (`unless @thank_authors.nil?`) : sans co-auteur à remercier, pas de pied du tout, compteur compris.
    return { etat: "sans_auteur", compte: nil } if autres.empty?

    nombre = carnet.thanks.count
    compte = nombre.positive? ? I18n.t("carnets.thanks.count", count: nombre) : nil

    prenoms = ->(membres) { membres.map { CarnetThank.first_name(_1) }.to_sentence }
    fait = carnet.thanks.find_by(member: member)
    montant = Semos.amount(CarnetThank::AMOUNT_CENTS)
    base = { compte: compte }
    if fait
      base.merge(etat: "fait", texte: I18n.t("carnets.thanks.done", names: prenoms.(autres), amount: Semos.amount(fait.amount_cents)))
    elsif !SemosAccount.wallet_of(member)&.active?
      base.merge(etat: "sans_portefeuille", texte: I18n.t("carnets.thanks.no_wallet", names: prenoms.(autres)),
                 portefeuille: I18n.t("carnets.thanks.open_wallet"))
    elsif (destinataires = CarnetThank.recipients(carnet, member)).empty?
      base.merge(etat: "indisponible", texte: I18n.t("carnets.thanks.unavailable"))
    else
      noms = prenoms.(destinataires)
      base.merge(etat: "ouvert", invite: I18n.t("carnets.thanks.prompt"), bouton: I18n.t("carnets.thanks.button", names: noms),
                 confirmer: I18n.t("carnets.thanks.confirm", names: noms, amount: montant), aide: I18n.t("carnets.thanks.hint", amount: montant))
    end
  end
end
