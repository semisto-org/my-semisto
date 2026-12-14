module Api
  module V1
    module Administratio
      # Notes de frais kilométriques du hub courant (#372). Même patron que
      # `Api::V1::Administratio::ExpensesController` : namespace dédié (les modèles
      # financiers ne sont pas des recordables, registre ISC-224), hub-scopé,
      # derrière le scope `administratio`.
      #
      # La soumission manuelle n'existe plus nulle part (#749 — les kilomètres se
      # saisissent sur le timesheet, le job du 1er du mois génère la note).
      #
      # Parité interface ↔ API (2026-10-05) — la DÉCISION et le PAIEMENT. Ils
      # avaient été tenus hors API parce qu'ils « engagent une identité » : c'est
      # vrai, et c'est précisément ce que porte le jeton — il EST la personne
      # (`Current.user`), et `ApiToken#scope?` recoupe à chaque requête son droit
      # `administratio`. Les gardes sont donc celles de l'écran, mot pour mot :
      #   • on n'agit que sur une note que l'on VOIT (`MileageClaim.visible_to` :
      #     un admin voit tout, un membre les siennes — sinon 404) ;
      #   • approuver / refuser : `MileageClaim#decidable_by?` (admin du hub, pas sa
      #     propre note sauf hub à admin unique, note encore à valider) ;
      #   • marquer payée : admin du hub, note approuvée ;
      #   • modifier (2026-10-20) : `MileageClaim#editable_by?` — admin du hub, ou
      #     l'auteur tant que la note est à valider ; km et tarif figés dès qu'une
      #     dépense est liée ;
      #   • supprimer : l'auteur tant que la note est à valider, ou un admin du hub
      #     si aucune dépense n'est liée (`MileageClaim#deletable_by?`).
      # Le décideur enregistré est le porteur du jeton, comme à l'écran.
      #
      # A12 (Administratif en React) — ce que le tableau v1 sait et que l'API
      # ne disait pas : l'exercice (`year`), les compteurs par statut, les
      # totaux du pied sur tout le filtre, le mode « tout le filtre » sans
      # pagination (`all=true`, plafonné), la fiche du panneau (ce que la
      # personne peut faire, la dépense liée) et l'édition en ligne d'UNE
      # cellule, avec la liste blanche de la v1.
      class MileageClaimsController < BaseController
        MAX_LIMIT = 200
        DEFAULT_LIMIT = 100
        # `all=true` : tout le filtre, comme le tableau v2 sans pagination ; au
        # delà, `capped` le dit. Les totaux portent toujours sur tout le filtre.
        CAP = 5_000
        class_attribute :plafond, default: CAP # abaissé par un test, jamais ailleurs
        # Les cellules modifiables du tableau v1 (`CHAMPS_EN_LIGNE`).
        FIELDS = ::Administratio::MileageClaimsController::CHAMPS_EN_LIGNE

        before_action :set_visible_claim, only: %i[update approve reject mark_paid destroy field]
        before_action :require_decider!, only: %i[approve reject]
        before_action :require_api_admin!, only: :mark_paid

        # GET /administratio/mileage_claims[?status=&year=&all=true|limit=&offset=]
        def index
          # Comme l'écran : un admin voit toutes les notes du hub, un membre les siennes.
          visibles = MileageClaim.visible_to(Current.user, current_hub)
          # L'exercice du tableau v1 : la période d'une note est un texte libre
          # (« 01-03/2026 »), la note se range donc à sa date de création.
          if (annee = annee_param)
            visibles = visibles.where(created_at: Date.new(annee).all_year.then { |r| r.first.beginning_of_day..r.last.end_of_day })
          end
          scope = visibles.with_status(params[:status])
          lignes = scope.recent.includes(:user, :expense)
          tout = ActiveModel::Type::Boolean.new.cast(params[:all])
          lignes = tout ? lignes.limit(plafond) : lignes.offset(offset).limit(limit)
          total = scope.count
          admin = admin? # une fois par requête, pas une fois par ligne

          render json: {
            mileage_claims: lignes.map { |claim| ligne_json(claim, admin) },
            year: annee, counts_by_status: MileageClaim::STATUSES.index_with(0).merge(visibles.group(:status).count),
            totals: { count: total, amount_cents: scope.sum(:amount_cents), kilometers: nombre(scope.sum(:kilometers)) },
            cap: (plafond if tout), capped: (total > plafond if tout)
          }.compact
        end

        # La fiche du panneau v1 : la note, sa dépense, qui l'a décidée, et ce
        # que le porteur du jeton peut en faire (les gardes de l'écran).
        def show
          claim = MileageClaim.visible_to(Current.user, current_hub).includes(:expense, :decided_by).find(params[:id])
          render json: fiche_json(claim)
        end

        # PATCH /administratio/mileage_claims/:id/field {field, value} — UNE
        # cellule du tableau v1 (période, trajet, kilomètres), avec ses refus :
        # note figée pour la personne, kilomètres d'une note adossée à sa
        # dépense, trajet sur plusieurs lignes (il se corrige dans la fiche).
        def field
          champ = params[:field].to_s
          return render_error("field_not_editable", :unprocessable_content, fields: FIELDS) unless FIELDS.include?(champ)
          return render_error("not_editable", :forbidden) unless @claim.editable_by?(Current.user)
          if cellule_refusee(@claim, champ)
            return render_error(champ == "kilometers" ? "amount_locked" : "journey_multiline", :unprocessable_content, field: champ)
          end

          valeur = champ == "kilometers" ? params[:value] : params[:value].to_s.strip
          unless @claim.update(MileageClaimEdit.attributes(ActionController::Parameters.new(champ => valeur), @claim))
            messages = @claim.errors.full_messages_for(champ.to_sym).presence || @claim.errors.full_messages
            return render_error("invalid", :unprocessable_content, field: champ, value: params[:value].to_s, messages: messages)
          end

          render json: fiche_json(@claim)
        end

        # PATCH — seules les clés envoyées s'écrivent (`MileageClaimEdit`).
        def update
          return render_error("not_editable", :forbidden) unless @claim.editable_by?(Current.user)

          @claim.update!(MileageClaimEdit.attributes(params, @claim))
          render json: MileageClaimResource.new(@claim).serialize
        end

        def approve
          @claim.approve!(by: Current.user)
          render json: MileageClaimResource.new(@claim).serialize
        end

        def reject
          @claim.reject!(by: Current.user, reason: params[:decision_reason])
          render json: MileageClaimResource.new(@claim).serialize
        end

        # Génère (ou solde) la dépense de remboursement à `paid_on` (défaut : aujourd'hui).
        def mark_paid
          return render_error("not_payable", :unprocessable_content) unless @claim.approved?

          @claim.mark_paid!(on: parsed_paid_on)
          render json: MileageClaimResource.new(@claim).serialize
        rescue ActiveRecord::RecordInvalid => e
          # Le verrou d'exercice porte sur la PIÈCE : la dépense de
          # remboursement ne s'écrit pas dans un exercice clôturé, et la note
          # reste approuvée (tout se défait ensemble).
          raise unless (code = verrou_exercice(e.record))

          render_error(code, :unprocessable_content, messages: e.record.errors.full_messages)
        end

        def destroy
          return render_error("undeletable", :forbidden) unless @claim.deletable_by?(Current.user)
          @claim.deletion_reason = params[:reason]
          unless @claim.destroy
            return render_error("undeletable", :unprocessable_content, messages: @claim.errors.full_messages)
          end

          head :no_content
        end

        private

        VERROUS = %i[fiscal_year_closed fiscal_year_closed_payment].freeze

        def verrou_exercice(record)
          details = record.errors.details[:base].map { |d| d[:error] }
          (details & VERROUS).any? ? "fiscal_year_closed" : nil
        end

        def annee_param
          a = params[:year].to_i
          a if a.between?(2000, 2100)
        end

        def nombre(decimal)
          d = decimal.to_d
          d.frac.zero? ? d.to_i : d.to_f
        end

        def admin? = current_hub.memberships.exists?(user_id: Current.user.id, role: "admin")

        # Une ligne du tableau v1 (`_rangee.html.erb`) : la note, son demandeur
        # tel que la cellule l'affiche, sa dépense (colonne « Dépense ») et les
        # cellules que le porteur du jeton peut modifier.
        def ligne_json(claim, admin)
          MileageClaimResource.new(claim).to_h.merge(
            requester_display_name: claim.requester_display_name,
            expense: claim.expense && { id: claim.expense.id, name: claim.expense.name },
            amount_locked: claim.amount_locked?,
            edit_fields: cellules(claim, admin)
          )
        end

        def cellules(claim, admin)
          return [] unless claim.editable_by?(Current.user, hub_admin: admin)

          FIELDS.reject { |f| cellule_refusee(claim, f) }
        end

        def fiche_json(claim)
          moi = Current.user
          admin = admin?
          {
            mileage_claim: MileageClaimResource.new(claim).to_h.merge(
              requester_display_name: claim.requester_display_name,
              decided_by_name: claim.decided_by&.display_name,
              decided_by_system: claim.decided_at.present? && claim.decided_by_id.nil?,
              amount_locked: claim.amount_locked?,
              # Le journal de la note (v1 `_piece_journal` de sa fiche) : chaque geste, qui, quand, ce qui a changé.
              journal: ::Administratio::JournalDePiece.lignes(claim),
              expense: claim.expense && { id: claim.expense.id, name: claim.expense.name,
                                          total_incl_vat_cents: claim.expense.total_incl_vat_cents, status: claim.expense.status },
              can: { edit: claim.editable_by?(moi, hub_admin: admin), decide: claim.decidable_by?(moi),
                     pay: admin && claim.approved?, delete: claim.deletable_by?(moi),
                     edit_fields: cellules(claim, admin) }
            )
          }
        end

        # Les cellules que la v1 refuse même à qui peut modifier la note.
        def cellule_refusee(claim, champ)
          (champ == "kilometers" && claim.amount_locked?) || (champ == "journey" && claim.journey.to_s.include?("\n"))
        end

        def set_visible_claim
          @claim = MileageClaim.visible_to(Current.user, current_hub).find(params[:id])
        end

        def require_decider!
          return if performed?
          render_error("not_decidable", :forbidden) unless @claim.decidable_by?(Current.user)
        end

        def parsed_paid_on
          Date.parse(params[:paid_on].to_s)
        rescue ArgumentError, TypeError
          Date.current
        end

        def limit
          return DEFAULT_LIMIT if params[:limit].blank?
          params[:limit].to_i.clamp(1, MAX_LIMIT)
        end

        # Pagination par décalage, comme /recordings : itérer offset += limit
        # jusqu'à une page plus courte que limit.
        def offset = [ params[:offset].to_i, 0 ].max
      end
    end
  end
end
