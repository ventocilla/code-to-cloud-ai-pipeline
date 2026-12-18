import os
from flask import Flask, request, g
from prometheus_flask_exporter import PrometheusMetrics
import time

from core.settings import settings
from core.logging import setup_logging, log_request

# Configurar sistema de logging
use_colors = settings.LOG_FORMAT == "colored"
main_logger = setup_logging(
    service_name=settings.SERVICE_NAME,
    log_level=settings.LOG_LEVEL,
    use_colors=use_colors
)

# Cria a aplicação Flask
app = Flask(__name__, static_folder="static", template_folder="templates")
app.config['SECRET_KEY'] = settings.SECRET_KEY

# Configurar logging para Flask
app.logger.handlers = main_logger.handlers
app.logger.setLevel(main_logger.level)

# Criar diretório para métricas Prometheus multiprocessing
os.makedirs(settings.PROMETHEUS_MULTIPROC_DIR, exist_ok=True)

# Configurar Prometheus metrics (sem rota: /metrics ficaria público no Load Balancer)
metrics = PrometheusMetrics(app, path=None)

# Configurar métricas customizadas
metrics.info('app_info', 'Application info', version=settings.SERVICE_VERSION)

def loggable_path():
    """Rota casada (ex.: /events/edit/<edit_token>), para não gravar o token de edição no log"""
    return request.url_rule.rule if request.url_rule else "rota não encontrada"

def log_exception(exc_info):
    main_logger.error(f"Erro não tratado: {request.method} {loggable_path()}", exc_info=exc_info)

# O padrão do Flask grava a URL completa, com o token de edição
app.log_exception = log_exception

# Middleware para logging de requisições
@app.before_request
def before_request():
    g.start_time = time.time()
    main_logger.debug(f"Iniciando requisição: {request.method} {loggable_path()}")

@app.after_request
def after_request(response):
    if hasattr(g, 'start_time'):
        duration = time.time() - g.start_time
        log_request(main_logger, request.method, loggable_path(), response.status_code)
        main_logger.debug(f"Requisição completada em {duration:.3f}s")
    return response

# Importar e registrar blueprints
from routers import api_router, health_router, page_router  # noqa: E402
app.register_blueprint(api_router.bp, url_prefix='/api/events')
app.register_blueprint(page_router.bp)
app.register_blueprint(health_router.bp)

main_logger.info(f"Aplicação Flask inicializada - Versão: {settings.SERVICE_VERSION}")
main_logger.info(f"Debug mode: {settings.DEBUG} | Log level: {settings.LOG_LEVEL}")

if __name__ == '__main__':
    app.run(host=settings.HOST, port=settings.PORT, debug=settings.DEBUG)