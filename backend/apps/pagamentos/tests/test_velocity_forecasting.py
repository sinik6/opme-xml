from datetime import date, timedelta
from decimal import Decimal

import pytest

from apps.contas.models import ContaMedica, StatusConta
from apps.pagamentos.models import Pagamento, VelocidadePagamentoOperadora
from apps.pagamentos.services.velocity_engine import (
    calcular_velocidade_operadora,
    projetar_previsoes_para_contas,
)
from apps.unidades.models import Convenio


@pytest.mark.django_db
class TestVelocityForecastingEngine:
    def test_calculo_motor_velocity_com_mediana_iqr_180_dias(self, unidade_hospital):
        convenio = Convenio.objects.create(nome="Bradesco Saude", registro_ans="005711")
        hoje = date.today()

        # Cria 5 contas liquidadas nos últimos 180 dias com deltas: 30, 45, 60, 90, 400 (outlier)
        deltas = [30, 45, 60, 90, 400]
        for i, delta in enumerate(deltas):
            data_atendimento = hoje - timedelta(days=delta + 10)
            data_pagamento = data_atendimento + timedelta(days=delta)
            conta = ContaMedica.objects.create(
                unidade=unidade_hospital,
                convenio=convenio,
                numero_conta=f"VEL-{i}",
                numero_guia=f"GUIA-{i}",
                paciente_ref="hash_vel",
                data_atendimento=data_atendimento,
                valor_apresentado=Decimal("1000.00"),
                valor_pago=Decimal("1000.00"),
                status_conta=StatusConta.PROCESSADA,
            )
            Pagamento.objects.create(
                conta=conta,
                data_pagamento=data_pagamento,
                valor_pago=Decimal("1000.00"),
                referencia_lote="RETORNO-TEST",
            )

        vel = calcular_velocidade_operadora(unidade_hospital.id, convenio.id, dias_historico=180)
        assert vel is not None
        assert vel.total_amostras == 5
        # O outlier de 400 dias é aparado pelo IQR; a mediana é próxima de 60 dias
        assert 45 <= vel.lag_mediano_dias <= 60

    def test_projecao_automatica_previsao_para_contas_faturadas_sem_pagamento(
        self, unidade_hospital
    ):
        convenio = Convenio.objects.create(nome="Amil Saude", registro_ans="326305")
        VelocidadePagamentoOperadora.objects.create(
            unidade=unidade_hospital,
            convenio=convenio,
            lag_mediano_dias=75,
            lag_medio_dias=Decimal("75.00"),
            total_amostras=20,
        )

        data_fat = date(2026, 5, 1)
        conta = ContaMedica.objects.create(
            unidade=unidade_hospital,
            convenio=convenio,
            numero_conta="FAT-01",
            numero_guia="GUIA-FAT-01",
            paciente_ref="hash_fat",
            data_atendimento=data_fat,
            valor_apresentado=Decimal("5000.00"),
            valor_pago=Decimal("0.00"),
            status_conta=StatusConta.RECEBIDA,
        )

        previsoes = projetar_previsoes_para_contas([conta.id])
        assert len(previsoes) == 1
        prev = previsoes[0]
        assert prev.conta_id == conta.id
        assert prev.valor_previsto == Decimal("5000.00")
        assert prev.data_prevista == data_fat + timedelta(days=75)
        assert prev.origem == "velocity_historico"

    def test_projecao_com_override_manual_de_dias_no_lote(self, unidade_hospital):
        convenio = Convenio.objects.create(nome="SulAmerica", registro_ans="006246")
        data_fat = date(2026, 6, 1)
        conta = ContaMedica.objects.create(
            unidade=unidade_hospital,
            convenio=convenio,
            numero_conta="FAT-OVERRIDE",
            numero_guia="GUIA-OVERRIDE",
            paciente_ref="hash_over",
            data_atendimento=data_fat,
            valor_apresentado=Decimal("3000.00"),
            status_conta=StatusConta.RECEBIDA,
        )

        # Fornecendo override explícito de 45 dias
        previsoes = projetar_previsoes_para_contas([conta.id], override_lag_dias=45)
        assert len(previsoes) == 1
        assert previsoes[0].data_prevista == data_fat + timedelta(days=45)
        assert previsoes[0].origem == "override_importacao"
