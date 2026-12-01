# 2026-11-04 — FOOD FOREST HEROES, étape 9 : le positionnement d'un membre.
# Les questions du formulaire Tally du Welcome Day (Y5zkGq), rangées dans
# `members.hero_profile` (jsonb) :
#   path        — où j'en suis (je découvre … je suis professionnel·le) ;
#   chantiers   — trois chantiers au plus, ceux de `Mission::CATEGORIES`,
#                 plus « other » (en parler d'abord) ;
#   time        — le temps que je peux donner ;
#   duration    — sur quelle durée ;
#   location, profession, attracted, contributions, message — en clair.
#
# `score(mission)` dit à quel point une mission à pourvoir lui correspond :
# le chantier d'abord, puis la durée, puis les premiers pas pour qui débute.
class HeroProfile
  PATHS = %w[discovering initiating practicing transitioning professional].freeze
  CHANTIERS = (Mission::CATEGORIES + %w[other]).freeze
  TIMES = %w[few_hours_month two_four_week half_day_week unknown].freeze
  DURATIONS = %w[one_off three_six_months six_twelve_months year_plus unknown].freeze
  TEXTS = %w[location profession attracted contributions message].freeze
  MAX_CHANTIERS = 3
  TEXT_LIMIT = 2000

  attr_reader :member, :errors

  def initialize(member)
    @member = member
    @data = (member.hero_profile || {}).stringify_keys
    @errors = []
  end

  def path = @data["path"].presence_in(PATHS)
  def time = @data["time"].presence_in(TIMES)
  def duration = @data["duration"].presence_in(DURATIONS)
  def chantiers = Array(@data["chantiers"]) & CHANTIERS
  def text(key) = @data[key.to_s].to_s
  def filled? = path.present? || chantiers.any?
  def complete? = path.present? && chantiers.any?
  def beginner? = %w[discovering initiating].include?(path)

  # Reçoit les champs du formulaire ; rend false (et `errors`) si on dépasse.
  def assign(params)
    chosen = Array(params[:chantiers]).map(&:to_s).compact_blank.uniq & CHANTIERS
    @errors << :too_many_chantiers if chosen.size > MAX_CHANTIERS
    @data = {
      "path" => params[:path].to_s.presence_in(PATHS),
      "chantiers" => chosen.first(MAX_CHANTIERS),
      "time" => params[:time].to_s.presence_in(TIMES),
      "duration" => params[:duration].to_s.presence_in(DURATIONS)
    }.merge(TEXTS.to_h { |k| [ k, params[k].to_s.strip.first(TEXT_LIMIT).presence ] }).compact
    @data["chantiers"] ||= []
    @errors.empty?
  end

  def save!
    member.update!(hero_profile: @data.merge("updated_at" => Time.current.iso8601))
  end

  def score(mission)
    return 0 unless mission.category && chantiers.include?(mission.category)
    points = 3
    points += 1 if duration_fits?(mission)
    points += 1 if mission.first_step? && beginner?
    points
  end

  # Les missions à pourvoir qui lui parlent, les plus proches d'abord.
  def for_you(missions, limit: 3)
    return [] unless complete?
    missions.select(&:open?).map { [ _1, score(_1) ] }.select { _2.positive? }
            .sort_by { |m, s| [ -s, -(m.published_at || m.created_at).to_i ] }.first(limit).map(&:first)
  end

  def wants?(mission) = member.hero_alerts? && mission.category.present? && chantiers.include?(mission.category)

  private

  def duration_fits?(mission)
    return false if duration.nil? || duration == "unknown"
    mission.one_off? ? duration == "one_off" : duration != "one_off"
  end
end
