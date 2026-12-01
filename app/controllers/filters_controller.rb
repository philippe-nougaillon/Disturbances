class FiltersController < ApplicationController
  before_action :set_filter, only: %i[ show edit update destroy ]
  before_action :is_user_authorized

  # GET /filters or /filters.json
  def index
    @filters = current_user.filters
  end

  # GET /filters/1 or /filters/1.json
  def show
  end

  # GET /filters/new
  def new
    @filter = Filter.new
  end

  # GET /filters/1/edit
  def edit
  end

  # POST /filters or /filters.json
  def create
    @filter = Filter.new(filter_params)

    respond_to do |format|
      if @filter.save
        format.html { redirect_to filter_url(@filter), notice: "Filtre créé avec succès." }
        format.json { render :show, status: :created, location: @filter }
      else
        format.html { render :new, status: :unprocessable_content }
        format.json { render json: @filter.errors, status: :unprocessable_content }
      end
    end
  end

  # PATCH/PUT /filters/1 or /filters/1.json
  def update
    respond_to do |format|
      if @filter.update(filter_params)
        format.html { redirect_to filter_url(@filter), notice: "Filtre modifié avec succès." }
        format.json { render :show, status: :ok, location: @filter }
      else
        format.html { render :edit, status: :unprocessable_content }
        format.json { render json: @filter.errors, status: :unprocessable_content }
      end
    end
  end

  # DELETE /filters/1 or /filters/1.json
  def destroy
    @filter.destroy

    respond_to do |format|
      format.html { redirect_to filters_url, notice: "Filtre supprimé avec succès." }
      format.json { head :no_content }
    end
  end

  private
    # Use callbacks to share common setup or constraints between actions.
    def set_filter
      @filter = Filter.find(params[:id])
    end

    # Only allow a list of trusted parameters through.
    def filter_params
      params.require(:filter).permit(:user_id, :name, :trains)
    end

    def is_user_authorized
      authorize @filter ? @filter : Filter
    end
end
