"""Zilor EDU: configure the local school and its model stack after migrations.

Does not create/publish unreviewed school curricula or credentials.
Run once via: python manage.py shell -c 'exec(open("deploy/zilor/bootstrap.py").read())'
"""
import os
from django.contrib.auth import get_user_model
from apps.accounts.models import Institution, Membership, PlatformConfig
from apps.llm.models import ModelConfig, PromptPack

model = os.getenv("ZILOR_MODEL", "qwen2.5:3b")
ollama = os.getenv("ZILOR_OLLAMA_URL", "http://ollama:11434")

school, _ = Institution.objects.get_or_create(
    slug="zilor-edu",
    defaults={
        "name": "Zilor EDU",
        "timezone": "America/Sao_Paulo",
        "session_mode": Institution.SessionMode.INDIVIDUAL,
    },
)
school.name = "Zilor EDU"
school.session_mode = Institution.SessionMode.INDIVIDUAL
school.timezone = "America/Sao_Paulo"
school.is_active = True
school.save()

platform = PlatformConfig.load()
platform.platform_name = "Zilor EDU"
platform.primary_color = "#386b69"
platform.secondary_color = "#d77855"
platform.accent_color = "#e6c18d"
platform.grades = [
    {"code": "6ANO", "name": "6º ano — Ensino Fundamental"},
    {"code": "7ANO", "name": "7º ano — Ensino Fundamental"},
    {"code": "8ANO", "name": "8º ano — Ensino Fundamental"},
    {"code": "9ANO", "name": "9º ano — Ensino Fundamental"},
    {"code": "1EM", "name": "1º ano — Ensino Médio"},
    {"code": "2EM", "name": "2º ano — Ensino Médio"},
    {"code": "3EM", "name": "3º ano — Ensino Médio"},
]
platform.save()

User = get_user_model()
admin_username = os.getenv("DJANGO_SUPERUSER_USERNAME", "ziloradmin")
admin = User.objects.get(username=admin_username)
Membership.objects.update_or_create(
    user=admin, institution=school,
    defaults={"role": Membership.Role.STAFF, "is_active": True},
)

# In the stock migrations, paid vendor models are selected automatically.
# Remove active paid configurations before making the local installation public.
ModelConfig.objects.filter(is_active=True).update(is_active=False)
configured = []
for purpose, _label in ModelConfig.Purpose.choices:
    if purpose in ("image_generation", "content_judge_figure_alignment"):
        continue  # Image/vision require separate, tested support.
    cfg, created = ModelConfig.objects.get_or_create(
        institution=school,
        name=f"Zilor Local — {purpose}",
        purpose=purpose,
        defaults={
            "provider": ModelConfig.Provider.LOCAL_OLLAMA,
            "model_name": model,
            "api_base": ollama,
            "api_key_env_var": "",
            "max_tokens": 1024,
            "temperature": 0.2,
            "is_active": True,
        },
    )
    cfg.provider = ModelConfig.Provider.LOCAL_OLLAMA
    cfg.model_name = model
    cfg.api_base = ollama
    cfg.api_key_env_var = ""
    cfg.api_key_encrypted = ""
    cfg.max_tokens = 1024
    cfg.temperature = 0.0 if "judge" in purpose else 0.2
    cfg.is_active = True
    cfg.save()
    configured.append(purpose)

PromptPack.objects.update_or_create(
    institution=None,
    name="Zilor EDU — Professor em português",
    defaults={
        "is_active": True,
        "system_prompt": (
            "Você é professor da Zilor EDU. Ensine em português brasileiro "
            "com rigor, respeito, clareza e método socrático. Estimule "
            "raciocínio, não apenas respostas prontas. Não invente fatos. "
            "Ao consultar uma base de conhecimento, cite a fonte e "
            "reconheça quando o material não permite responder."
        ),
        "teaching_style_prompt": (
            "Explique por etapas, investigue dúvidas e ofereça exemplos "
            "apropriados à idade. Proponha recuperação quando necessário."
        ),
        "safety_prompt": (
            "Proteja dados de menores. Não divulgue informações pessoais. "
            "Encaminhe situações de risco e decisões pedagógicas sensíveis "
            "à supervisão de um educador responsável."
        ),
        "format_rules_prompt": "Sempre se comunique em português do Brasil.",
    },
)

print("Zilor EDU configurada:", school.slug)
print("Modelo local:", model)
print("Finalidades configuradas:", ", ".join(configured))
print("Geracao de imagens: desativada ate validacao separada")
print("Administracao humana e auditoria preservadas")
