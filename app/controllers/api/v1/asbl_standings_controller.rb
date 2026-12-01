module Api
  module V1
    # 2026-10-18 — « Cette adresse est-elle membre de l'ASBL, en ordre de
    # cotisation, dans ce hub ? » Une seule question, une seule réponse, pour
    # Semisto Terranova (le SaaS public de design) qui accorde 20 € de remise sur
    # le plan Home aux membres en ordre.
    #
    # Vie privée, par construction :
    # - POST avec l'adresse dans le CORPS JSON, jamais dans l'URL : elle ne finit
    #   ni dans les journaux d'accès ni dans ceux de Rails (`:email` est filtré par
    #   `filter_parameter_logging.rb`) ;
    # - la réponse ne porte QUE `in_good_standing` et `paid_through` : ni nom, ni
    #   identifiant, ni type d'adhésion ;
    # - une adresse inconnue, un membre échu et un membre sans cotisation répondent
    #   la même chose (`false`, `null`, en 200) : la réponse ne dit jamais si la
    #   personne existe, seulement si elle est en ordre. `paid_through` n'est donc
    #   rendu que pour une adhésion en ordre ;
    # - scope dédié `asbl:standing` (ApiToken::ASBL_STANDING), que seul un admin du
    #   hub peut exercer : le jeton qu'en détient Terranova ne peut rien d'autre.
    #
    # La vérité vient du modèle (`MemberEnrollment#in_good_standing?` et
    # `#paid_through`), la même que l'écran Administratio › Membres.
    class AsblStandingsController < BaseController
      self.service_scopes_served = [ ApiToken::ASBL_STANDING ].freeze
      before_action { require_scope!(ApiToken::ASBL_STANDING) }

      def show
        enrollments = enrollments_for(params.require(:email))
        standing = enrollments.select(&:in_good_standing?)
        render json: {
          in_good_standing: standing.any?,
          paid_through: standing.filter_map(&:paid_through).max&.iso8601
        }
      end

      private

      # L'adresse peut vivre à trois endroits : le `Member` (identité globale),
      # le `User` qui le prolonge (adresse de connexion, qui peut avoir divergé),
      # et la fiche `Contact` du hub liée au membre (lien CRM). Toutes sont
      # comparées sans casse ni espaces ; seules les adhésions DE CE HUB comptent.
      def enrollments_for(raw_email)
        email = raw_email.to_s.strip.downcase
        return MemberEnrollment.none if email.blank?

        member_ids = [ Member.find_by_any_email(email)&.id ].compact + # 2026-10-21 — et ses secondaires
                     User.where(email_address: email).where.not(member_id: nil).pluck(:member_id) +
                     Contact.where(hub: Current.hub).where.not(member_id: nil)
                            .where("LOWER(TRIM(contacts.email)) = ?", email).pluck(:member_id)
        return MemberEnrollment.none if member_ids.empty?

        MemberEnrollment.where(hub: Current.hub, member_id: member_ids.uniq).includes(:membership_fees)
      end
    end
  end
end
