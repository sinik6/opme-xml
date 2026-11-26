from datetime import date
from decimal import Decimal

import pytest
from rest_framework import status
from rest_framework.test import APIClient

from apps.contas.models import ContaMedica, StatusConta
from apps.pagamentos.models import Pagamento


@pytest.mark.django_db
class TestAutomatedSettlementAndManualDeprecation:
    def test_bloqueio_post_manual_pagamentos_retorna_405(self, usuario_admin, unidade_hospital):
        """Regra de Ouro: Pagamentos manuais avulsos estão completamente descontinuados (HTTP 405)."""
        client = APIClient()
        client.force_authenticate(user=usuario_admin)
        conta = ContaMedica.objects.create(
            unidade=unidade_hospital,
            numero_conta="1001",
            numero_guia="2001",
            paciente_ref="hash123",
            valor_apresentado=Decimal("500.00"),
            status_conta=StatusConta.PROCESSADA,
        )

        response = client.post(
            "/api/v1/pagamentos/",
            data={
                "conta": str(conta.id),
                "data_pagamento": "2026-05-15",
                "valor_pago": "500.00",
                "referencia_lote": "LOTE-MANUAL",
            },
            format="json",
        )
        assert response.status_code == status.HTTP_405_METHOD_NOT_ALLOWED

    def test_estorno_pagamento_via_delete_autorizado(self, usuario_admin, unidade_hospital):
        """DELETE em /api/v1/pagamentos/{id}/ permanece permitido para faturistas/admins realizarem estornos auditados."""
        client = APIClient()
        client.force_authenticate(user=usuario_admin)
        conta = ContaMedica.objects.create(
            unidade=unidade_hospital,
            numero_conta="1002",
            numero_guia="2002",
            paciente_ref="hash123",
            valor_apresentado=Decimal("1000.00"),
            valor_pago=Decimal("400.00"),
            status_conta=StatusConta.PROCESSADA,
        )
        pag = Pagamento.objects.create(
            conta=conta,
            data_pagamento=date(2026, 5, 20),
            valor_pago=Decimal("400.00"),
            referencia_lote="LOTE-RETORNO-01",
            usuario=usuario_admin,
        )

        resp = client.delete(f"/api/v1/pagamentos/{pag.id}/")
        assert resp.status_code == status.HTTP_204_NO_CONTENT
        assert not Pagamento.objects.filter(id=pag.id).exists()
        conta.refresh_from_db()
        assert conta.valor_pago == Decimal("0.00")
