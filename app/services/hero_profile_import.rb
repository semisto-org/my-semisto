# 2026-11-04 — FOOD FOREST HEROES, étape 9 : reprendre les réponses du
# formulaire Tally du Welcome Day (Y5zkGq) dans « Mon positionnement ».
#
# Une réponse se rattache à un membre par son adresse e-mail (principale ou
# secondaire). On ne remplit QUE les positionnements vides : ce qu'un membre a
# écrit lui-même dans My Semisto ne s'écrase jamais. Les réponses viennent de
# l'API Tally (`TALLY_API_KEY`) ou d'un fichier JSON au même format.
#
# Aucune donnée personnelle n'est écrite ici : seuls les identifiants des
# questions et les libellés des choix du formulaire.
class HeroProfileImport
  FORM_ID = "Y5zkGq".freeze
  QUESTIONS = {
    "MOqXMM" => :email, "JRxqMo" => :location, "gA1avO" => :profession, "yyRMzg" => :attracted,
    "XGkLzg" => :path, "8kyqM5" => :chantiers, "0Myday" => :contributions, "zzojLR" => :time,
    "5kDbMo" => :duration, "dA1Evo" => :message
  }.freeze
  # Le début de chaque libellé de choix, sans accents ni casse.
  CHOICES = {
    path: { "je decouvre" => "discovering", "je m'initie" => "initiating", "j'ai une pratique" => "practicing",
            "je suis en transition" => "transitioning", "je suis deja professionnel" => "professional" },
    chantiers: { "communication" => "communication", "semisto experience" => "experience", "mise en oeuvre" => "implementation",
                 "aide logistique" => "academy_logistics", "semisto kids" => "kids", "pepiniere" => "nursery_school",
                 "nourrir la base" => "plant_database", "organisation de conferences" => "conferences",
                 "cross_cutting" => "transversal", "autre" => "other" },
    time: { "quelques heures" => "few_hours_month", "2-4h" => "two_four_week", "un demi-jour" => "half_day_week",
            "je ne sais pas" => "unknown" },
    duration: { "ponctuel" => "one_off", "3-6 mois" => "three_six_months", "6 mois" => "six_twelve_months",
                "1 an" => "year_plus", "je ne sais pas" => "unknown" }
  }.freeze

  Result = Struct.new(:imported, :skipped_filled, :unknown_email, keyword_init: true)

  def self.fetch(api_key, form_id: FORM_ID)
    submissions = []
    page = 1
    loop do
      uri = URI("https://api.tally.so/forms/#{form_id}/submissions?page=#{page}&filter=completed")
      request = Net::HTTP::Get.new(uri, "Authorization" => "Bearer #{api_key}")
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 30) { _1.request(request) }
      raise "Tally #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      body = JSON.parse(response.body)
      submissions.concat(Array(body["submissions"]))
      break unless body["hasMore"]
      page += 1
    end
    submissions
  end

  def initialize(submissions)
    @submissions = submissions
  end

  def run!(dry_run: false)
    result = Result.new(imported: 0, skipped_filled: 0, unknown_email: 0)
    @submissions.each do |submission|
      answers = self.class.answers(submission)
      member = member_for(answers[:email])
      next result.unknown_email += 1 unless member
      profile = HeroProfile.new(member)
      next result.skipped_filled += 1 if profile.filled?
      profile.assign(answers.except(:email).with_indifferent_access)
      profile.save! unless dry_run
      result.imported += 1
    end
    result
  end

  def self.answers(submission)
    Array(submission["responses"]).each_with_object({}) do |response, out|
      key = QUESTIONS[response["questionId"]]
      next unless key
      out[key] = CHOICES.key?(key) ? choose(key, response["answer"]) : text(response["answer"])
    end.tap { _1[:path] = Array(_1[:path]).first; _1[:time] = Array(_1[:time]).first; _1[:duration] = Array(_1[:duration]).first }
  end

  def self.choose(key, answer)
    Array(answer).flatten.filter_map do |label|
      folded = I18n.transliterate(label.to_s).downcase.tr("’", "'").squish
      CHOICES[key].find { |start, _| folded.start_with?(start) }&.last
    end.uniq
  end

  def self.text(answer) = Array(answer).flatten.map(&:to_s).join(", ").strip

  private

  def member_for(email)
    email = email.to_s.strip
    email.present? ? Member.find_by_any_email(email) : nil
  end
end
