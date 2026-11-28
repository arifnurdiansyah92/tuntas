# Checks an OpenAI-compatible endpoint with the API key and endpoint typed into the Tuntas AI settings form,
# before they are saved, and returns the models it offers for the model dropdowns.
class SuperAdmin::LlmConnectionChecksController < SuperAdmin::ApplicationController
  def create
    result = Llm::ModelCatalogService.new(api_key: params[:api_key], endpoint: params[:endpoint]).perform
    render json: result, status: result[:ok] ? :ok : :unprocessable_entity
  end
end
