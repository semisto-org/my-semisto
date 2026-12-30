module Api
  module V1
    # ISC-1584 — les PROPOSITIONS de points d'ordre du jour par l'API : lire,
    # déposer, retirer, et les deux gestes d'organisateur (valider, reporter).
    # L'annexe s'expose via le recording de l'événement (patron AgendaItem),
    # jamais en ressource parallèle.
    #
    # Aucune garde n'est réécrite ici : elles vivent au modèle
    # (`AgendaProposal`) et ce contrôleur les TRADUIT, chacune sous son code —
    # un client doit pouvoir distinguer « je ne participe pas » de « je
    # n'organise pas » de « il n'y a pas de réunion suivante ».
    class AgendaProposalsController < BaseController
      before_action { require_scope!(:projecto) }
      include MeetingModeGuarded

      rescue_from AgendaProposal::NotProposer, with: -> { render_error("participants_only", :forbidden) }
      rescue_from AgendaProposal::NotOrganizer, AgendaItem::NotOrganizer, with: -> { render_error("organizers_only", :forbidden) }
      rescue_from AgendaProposal::NotAuthor, with: -> { render_error("author_or_organizers_only", :forbidden) }
      rescue_from AgendaProposal::EventCancelled, with: -> { render_error("event_cancelled", :conflict) }
      rescue_from AgendaProposal::Closed, with: -> { render_error("proposals_closed", :conflict) }
      rescue_from AgendaProposal::NotSupporter, with: -> { render_error("supporters_only", :forbidden) }
      rescue_from AgendaProposal::NotRefused, with: -> { render_error("not_refused", :conflict) }
      rescue_from AgendaProposal::NoNextMeeting do |e|
        render_error("no_next_meeting", :unprocessable_content, message: e.message)
      end

      # La liste, et — pour CE porteur de jeton — ce qu'il peut en faire : la
      # réunion où un report atterrirait (nulle quand il n'y en a pas), et ses
      # deux droits. Un client n'a pas à recalculer les règles du modèle.
      def index
        proposals = entry.agenda_proposals.includes(:author, :refused_by, :supporters, postponed_from: :recording)
        target = entry.postpone_target(Current.user)
        render json: {
          agenda_proposals: proposals.map { |p| serialize(p) },
          can_propose: entry.proposable_by?(Current.user),
          proposals_closed: entry.proposals_closed?,
          can_decide: entry.organized_by?(Current.user),
          postpone_target: target && edition(target)
        }
      end

      def create
        proposal = entry.agenda_proposals.create!(params.permit(:title, :description).merge(author: Current.user))
        render json: { agenda_proposal: serialize(proposal) }, status: :created
      end

      def destroy
        proposal.discard!(Current.user)
        head :no_content
      end

      # → le POINT créé en fin d'ordre du jour (même forme que /agenda_items).
      def accept
        item = proposal.accept!(Current.user)
        render json: { agenda_item: { id: item.id, kind: item.kind, title: item.display_title,
                                      owner_id: item.owner_id, position: item.position,
                                      description_html: item.description_html } }, status: :created
      end

      # → la proposition, réattachée à la réunion cible.
      def postpone
        target = proposal.postpone!(Current.user)
        render json: { agenda_proposal: serialize(proposal.reload), postponed_to: edition(target) }
      end

      # Michael, 2026-12-15 — refuser avec une note (facultative), puis la
      # modifier ou la supprimer (`note` vide). L'auteur est prévenu.
      def refuse
        render json: { agenda_proposal: serialize(proposal.refuse!(Current.user, params[:note])) }
      end

      def refusal_note
        render json: { agenda_proposal: serialize(proposal.update_refusal_note!(Current.user, params[:note])) }
      end

      # « 👍 » : soutenir un point proposé, ou retirer son soutien.
      def support
        proposal.support!(Current.user)
        render json: { agenda_proposal: serialize(proposal.reload) }
      end

      def unsupport
        proposal.unsupport!(Current.user)
        render json: { agenda_proposal: serialize(proposal.reload) }
      end

      private

      # `openable_recordings` et non `visible_recordings` : la fiche d'une réunion
      # se LIT par tout le hub (#1170), et le participant désigné qui n'a que la
      # lecture du projet y propose (décision Michael, 29/09) — l'API suit l'écran.
      # Toute écriture reste bornée par la garde du modèle.
      def entry
        @entry ||= openable_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def proposal = @proposal ||= entry.agenda_proposals.find(params[:id])

      def edition(e)
        { recording_id: e.recording&.id, title: e.recording&.title, starts_at: e.starts_at }
      end

      def serialize(p)
        {
          id: p.id,
          title: p.title,
          description: p.description,
          author: RecordingResource::PERSONNE.call(p.author),
          postponed_from: p.postponed_from&.then { |e| edition(e) },
          postponed_at: p.postponed_at,
          refused_at: p.refused_at,
          refused_by: p.refused_by&.then { |u| RecordingResource::PERSONNE.call(u) },
          refusal_note: p.refusal_note,
          supporters: p.supporters.map { |u| RecordingResource::PERSONNE.call(u) },
          created_at: p.created_at,
          updated_at: p.updated_at
        }
      end
    end
  end
end
