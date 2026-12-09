module Api
  module V1
    # v2 : le guide des Semos (D32), jumeau de l'écran My Semisto
    # `MySemisto::SemosGuideController`, réservé aux membres de l'association
    # (D33) comme lui.
    #
    #   GET /my/semos/guide            le sommaire ; avec `q`, la recherche dans
    #                                  tout le guide (100 caractères au plus) ;
    #   GET /my/semos/guide/:chapter   un chapitre : ses paragraphes (et ceux
    #                                  « pas encore en service »), ce qu'il dit
    #                                  au membre (`SemosGuide::Personal`), la
    #                                  charte, les débouchés, le journal ou la
    #                                  FAQ selon le chapitre, et ses voisins.
    #
    # Le texte vient de `SemosGuide`, les valeurs de la règle en vigueur : rien
    # n'est réécrit ici. Comme la v1, tant que le hub du membre n'a pas de règle
    # Semos, il n'y a rien à expliquer (404 `not_open`). Lecture seule, sans
    # X-Hub-Id : la règle est celle du hub du portefeuille, comme « Mes Semos ».
    class MySemosGuideController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      QUERY_MAX = 100

      before_action :load_guide

      def index
        query = params[:q].to_s.strip.first(QUERY_MAX)
        results = query.present? ? @guide.search(query) : nil
        render json: { my_semos_guide: {
          query: query.presence,
          chapters: @guide.chapters.map { chapter_link(_1) },
          results: results&.map { chapter_link(_1) }
        } }
      end

      def show
        chapter = SemosGuide.chapter?(params[:chapter]) && @guide.chapter_for(params[:chapter])
        return render_error("not_found", :not_found) unless chapter

        personal = SemosGuide::Personal.new(@guide, @semos.member)
        previous, following = @guide.neighbours(chapter.key).map { |key| key && chapter_link(@guide.chapter_for(key)) }
        render json: { my_semos_guide_chapter: {
          **chapter_link(chapter),
          paragraphs: chapter.paragraphs.map { { text: _1.text, soon: _1.soon.present? } },
          personal: personal.lines(chapter.key),
          invite_to_activate: personal.invite_to_activate?(chapter.key),
          charter: (charter_json if chapter.key == "charter"),
          outlets: (@guide.outlets.map { outlet_json(_1) } if chapter.key == "spend"),
          journal: (@guide.journal.map { journal_json(_1) } if chapter.key == "journal"),
          questions: (@guide.questions.map { { question: _1.question, answer: _1.answer } } if chapter.key == "faq"),
          previous: previous,
          next: following
        } }
      end

      private

      def load_guide
        return if performed?
        @semos = MesSemos.new(current_member)
        return render_error("asbl_members_only", :forbidden) if @semos.reserve?
        return render_error("not_open", :not_found, message: I18n.t("my_semisto.semos.not_open")) unless @semos.policy
        @guide = SemosGuide.new(@semos.policy)
      end

      def chapter_link(chapter) = { key: chapter.key, number: chapter.number, title: chapter.title, summary: chapter.summary }

      def charter_json
        charter = @guide.charter
        { title: charter.title, articles: charter.articles.map { { number: _1.number, title: _1.title, body: _1.body } } }
      end

      # Une ligne de la table du chapitre 3, avec les mots de la v1.
      def outlet_json(outlet)
        cap = outlet.member_yearly_cap &&
          I18n.t(outlet.pole_wide_cap? ? "semos.guide.outlets.cap_shared" : "semos.guide.outlets.cap_own", cap: outlet.member_yearly_cap, pole: outlet.pole.label)
        stock = I18n.t("semos.guide.outlets.stock", count: outlet.stock) unless outlet.stock.nil?
        { id: outlet.id, title: outlet.title, pole: outlet.pole.label, price_cents: outlet.price_cents,
          limits: [ cap, stock ].compact.join(" · ").presence || I18n.t("semos.guide.outlets.no_cap") }
      end

      def journal_json(entry)
        { date: entry.date, date_text: I18n.l(entry.date, format: "%-d %B %Y"), lines: entry.lines, upcoming: entry.upcoming }
      end
    end
  end
end
