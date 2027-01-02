module Public
  # « Ça te tenterait ? » (Michael, 2027-01-02): the public question about an idea of
  # the Academy, behind a random token. It shows what the team wrote for it (question,
  # text, periods, price), never an answer nor how many there are; the same thanks
  # whether the e-mail is new or already known. Dedicated write under CSRF, rate
  # limited, with a honeypot; flat 404 otherwise. A closed test says so, and leads to
  # the registration once the activity created from the idea is announced.
  class InterestTestsController < ActionController::Base
    layout "interest"
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_test
    rate_limit to: 10, within: 10.minutes, only: :create, with: -> { redirect_to public_interest_path(params[:token]), alert: t("interest_test.public.too_many") }

    def show
      @answer = @test.answers.new
      render :closed unless @test.open?
    end

    def create
      return render(:closed) unless @test.open?
      # Honeypot: a robot fills everything, a person does not see this field.
      return redirect_to(public_interest_thanks_path(@test.token)) if params[:website].present?

      fields = params.permit(:first_name, :email, :price_answer, :comment, periods: [])
      @answer = @test.answers.find_or_initialize_by(email: InterestAnswer.normalize_value_for(:email, fields[:email].to_s))
      @answer.assign_attributes(first_name: fields[:first_name].to_s, comment: fields[:comment].to_s, periods: fields[:periods],
                                price_answer: (fields[:price_answer] if @test.price_cents && InterestAnswer::PRICE_ANSWERS.include?(fields[:price_answer])))
      return redirect_to(public_interest_thanks_path(@test.token)) if @answer.save(context: :public_form)

      render :show, status: :unprocessable_entity
    rescue ActiveRecord::RecordNotUnique
      # The same form sent twice: the first one is kept.
      redirect_to public_interest_thanks_path(@test.token)
    end

    def thanks; end

    private

    def load_test
      @test = InterestTest.includes(idea_note: :hub).find_by(token: params[:token].to_s)
      head :not_found unless @test
    end

    def use_public_locale(&) = I18n.with_locale(I18n.default_locale, &)
  end
end
