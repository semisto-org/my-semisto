module MySemisto
  # 2026-11-04 — LA CARTE DE MEMBRE animée (refonte « forêt comestible »).
  # Le membre la fait à son image : une plante (les illustrations aquarelle du
  # Design System), une couleur de fruit, une phrase. Au verso : son adhésion,
  # un QR vers sa fiche de l'annuaire, et, s'il le veut, ses tampons et ses
  # Semos. Ce qui se lit ici vient des adhésions (`MemberEnrollment`), des
  # cotisations, de l'herbier (`Herbarium`) et des badges Food Forest Heroes.
  class MemberCard
    PLANTS = %w[pommier alisma oxalis foret].freeze
    FRUITS = %w[plum cherry raspberry blackberry blueberry greengage apricot pumpkin blackcurrant].freeze
    PHRASE_MAX = 90
    STAMPS = 8

    # Un tampon au verso : une activité vécue (Academy) ou un badge (Heroes).
    Stamp = Data.define(:pole, :label)

    def initialize(member, today: Date.current)
      @member = member
      @today = today
    end

    attr_reader :member

    def enrollments
      @enrollments ||= member.member_enrollments.associatives.includes(:hub, :membership_fees).to_a
    end

    def effectif? = enrollments.any? { _1.membership_type == "effectif" }

    def since
      enrollments.filter_map(&:joined_on).min || enrollments.map { _1.created_at.to_date }.min
    end

    def hubs = enrollments.map(&:hub).uniq

    # Le numéro de membre : stable, lisible, sur quatre chiffres au moins.
    def number = format("%04d", member.id)

    # La cotisation qui couvre aujourd'hui, la plus lointaine.
    def valid_until
      enrollments.flat_map(&:membership_fees)
                 .select { _1.status == "paid" && _1.ends_on.present? && _1.ends_on >= @today }
                 .map(&:ends_on).max
    end

    # Les tampons de l'herbier (`Herbarium`), du plus ancien au plus récent,
    # puis les badges Food Forest Heroes.
    def stamps
      @stamps ||= begin
        lived = Herbarium.new(member, today: @today).collected.reverse.map { Stamp.new(pole: _1.pole, label: _1.title) }
        badges = member.member_badges.order(:awarded_at).map do |badge|
          Stamp.new(pole: :heroes, label: I18n.t("missions.journey.badge_names.#{badge.key}"))
        end
        (lived + badges).last(STAMPS)
      end
    end

    def semos_cents
      SemosAccount.wallet_of(member)&.balance_cents
    end
  end
end
