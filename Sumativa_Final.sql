/*============================================================================
SISTEMA HOTEL "LA ULTIMA OPORTUNIDAD"
ALONSO BASUALDO
============================================================================*/

/*CASO 1: TRIGGER DE AUDITORIA Y ACTUALIZACION DINAMICA DE CONSUMOS*/

CREATE OR REPLACE TRIGGER TRG_AUDITA_CONSUMOS
AFTER INSERT OR UPDATE OR DELETE ON CONSUMO
FOR EACH ROW
BEGIN
    -- SI SE 'INSERTA' UN NUEVO CONSUMO, SUMAMOS AL TOTAL DEL HUESPED
    IF INSERTING THEN
        UPDATE total_consumos
        SET monto_consumos = monto_consumos + :NEW.monto
        WHERE id_huesped = :NEW.id_huesped;
        
        -- SI EL HUESPED NO EXISTIA EN LA TABLA DE TOTALES, SE CREARA
        IF SQL%ROWCOUNT = 0 THEN
            INSERT INTO total_consumos (id_huesped, monto_consumos)
            VALUES (:NEW.id_huesped, :NEW.monto);
        END IF;
    
    --SI SE 'ACTUALIZA' RESTAMOS EL MONTO VIEJO Y SUMAMOS EL NUEVO
    ELSIF UPDATING THEN
        UPDATE total_consumos
        SET monto_consumos = (monto_consumos - :OLD.monto) + :NEW.monto
        WHERE id_huesped = :NEW.id_huesped;
        
    -- SI SE 'ELIMINA', RESTAMOS EL MONTO ELIMINADO DEL TOTAL
    ELSIF DELETING THEN
        UPDATE total_consumos
        SET monto_consumos = monto_consumos - :OLD.monto
        WHERE id_huesped = :OLD.id_huesped;
    END IF;
END;
/

/* ===== BLOQUE ANONIMO DE PRUEBAS DEL TRIGGER DEL CASO 1 ===== */
DECLARE
    v_nuevo_id NUMBER;
BEGIN
    --OBTEENMOS LA SIGUIENTE ID PARA INSERTAR
    SELECT NVL(MAX(id_consumo),0) + 1 INTO v_nuevo_id FROM consumo;
    
    -- 1 INSERTAMOS UN NUEVMO CONSUMO (cliente 340006, reserva 1587, monto 150)
    INSERT INTO consumo(id_consumo, id_reserva, id_huesped, monto)
    VALUES(v_nuevo_id, 1587,340006,150);
    
    --2 ELIMINAMOS EL CONSUMO DEL ID 11473
    DELETE FROM consumo WHERE id_consumo = 11473;
    
    --3 ACTUALIZAMOS A UD$95 EL MONTO DEL CONSUMO CON ID 10688
    UPDATE consumo SET monto = 95 WHERE id_consumo = 10688;
    
    COMMIT;
    DBMS_OUTPUT.PUT_LINE('PRUEBASDEL TRIGGER CASO 1, EJECUTADAS SATISFACTORIAMENTE');
END;
/

/*===============================================================================
CASO 2: GESTION DE COBRANZAS Y FACTURACION
===============================================================================*/

--CREACION DEL PACKAGE 
CREATE OR REPLACE PACKAGE PKG_HOTEL_TOURS IS
    --variable publica
    g_monto_tours NUMBER;
    
    --FUNCION PARA DETERMINAR MONTO EN DOLARES DE LOS TOURS
    FUNCTION FN_MONTO_TOURS(p_id_huesped NUMBER) RETURN NUMBER;
END PKG_HOTEL_TOURS;
/

CREATE OR REPLACE PACKAGE BODY PKG_HOTEL_TOURS IS
    FUNCTION FN_MONTO_TOURS(p_id_huesped NUMBER) RETURN NUMBER IS
        v_total_tours NUMBER := 0;
    BEGIN
        SELECT NVL(SUM(t.valor_tour * ht.num_personas), 0)
            INTO v_total_tours
            FROM huesped_tour ht
            JOIN tour t ON ht.id_tour = t.id_tour
            WHERE ht.id_huesped = p_id_huesped;
            
          RETURN v_total_tours;
    EXCEPTION
        WHEN OTHERS THEN
            RETURN 0;
    END FN_MONTO_TOURS;
END PKG_HOTEL_TOURS;
/

--FUNCIONES ALMACENADAS PRINCIPALES E INDEPENDIENTES

-- PRIMERA FUNCION: RETORNA LA AGENCIA (CON CONTROL DE ERRORES Y TABLA REG_ERRORES)
CREATE OR REPLACE FUNCTION FN_OBTENER_AGENCIA (p_id_huesped NUMBER) RETURN VARCHAR2 IS
    PRAGMA AUTONOMOUS_TRANSACTION;  --AQUI PERMITIMOS INSERTAR EL ERROR SIN FRENAR EL PROCESO
    v_nombre_agencia VARCHAR2(50);
    v_err_msg VARCHAR2(300);
BEGIN
    SELECT a.nom_agencia
     INTO v_nombre_agencia
     FROM huesped h
     JOIN agencia a ON h.id_agencia = a.id_agencia
    WHERE h.id_huesped = p_id_huesped;
    
    RETURN v_nombre_agencia;    
EXCEPTION   
    WHEN NO_DATA_FOUND THEN
        --SI NO TIENE AGENCIA, REGISTRAMOS EL ERROR
        v_err_msg := 'ORA-01403: No se ha encontrado ningún dato';
        INSERT INTO reg_errores (id_error, NOMSUBPROGRAMA, MSG_ERROR )
        VALUES (sq_error.NEXTVAL, 'Error en la funcion FN_AGENCIA al recuperar la agencia del huesped con id ' || p_id_huesped, v_err_msg);
        COMMIT;
        RETURN 'NO REGISTRA AGENCIA';
    WHEN OTHERS THEN
        v_err_msg:= SUBSTR(SQLERRM, 1 , 300);
        INSERT INTO reg_errores(ID_ERROR, NOMSUBPROGRAMA, MSG_ERROR)
        VALUES (sq_error.nextval, 'Error en la funcion FN_AGENCIA al recuperar la agencia del huesped con id ' || p_id_huesped, v_err_msg);
        COMMIT;
        RETURN 'NO REGISTRA AGENCIA';
END FN_OBTENER_AGENCIA;
/

--SIGUIENTE FUNCION: DETERMINAMOS EL MONTO EN DOLARES DE LOS CONSUMOS DEL HUESPED
CREATE OR REPLACE FUNCTION FN_OBTENER_CONSUMOS(p_id_huesped NUMBER) RETURN NUMBER IS
    PRAGMA AUTONOMOUS_TRANSACTION;
    v_monto NUMBER;
    v_err_msg VARCHAR2(300);
BEGIN
    SELECT monto_consumos
    INTO v_monto
    FROM total_consumos
    WHERE id_huesped = p_id_huesped;
    
    RETURN v_monto;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        V_ERR_MSG := 'ORA-01403: No se ha encontrado ningún dato';
        INSERT INTO reg_errores (id_error, NOMSUBPROGRAMA, MSG_ERROR)
        VALUES (sq_error.NEXTVAL,'Error en la funcion FN_CONSUMOS al recuperar los consumos del cliente con Id ' || p_id_huesped, v_err_msg);
        COMMIT;
        RETURN 0;
    WHEN OTHERS THEN
        v_err_msg := SUBSTR(SQLERRM, 1, 300);
        INSERT INTO reg_errores(id_error, nomsubprograma, msg_error)
        VALUES (sq_error.NEXTVAL, 'Error en la funcion FN_CONSUMOS al recuperar los consumos del cliente con Id ' || p_id_huesped, v_err_msg);
        COMMIT;
        RETURN 0;
END FN_OBTENER_CONSUMOS;
/

--FUNCIONES ADICIONALES 
--FUNCION QUE OBTIENE EL DESCUENTO EN BASE A LOS TRAMOS DE CONSUMO
CREATE OR REPLACE FUNCTION FN_PORC_DESCUENTO_CONSUMO(p_monto NUMBER ) RETURN NUMBER IS
    v_pct_descuento NUMBER := 0;
BEGIN
    SELECT pct INTO v_pct_descuento
    FROM tramos_consumos
    WHERE p_monto BETWEEN VMIN_TRAMO AND VMAX_TRAMO;
    
    RETURN v_pct_descuento;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RETURN 0; -- SI SUPERA LOS TRAMOS O NO HAY, NO OBTIENE DESCUENTO
END FN_PORC_DESCUENTO_CONSUMO;
/

--FUNCION PARA CALCULAR LA CANTIDAD DE PERSONAS SEGUN LAS HABITACIONES RESERVADAS
CREATE OR REPLACE FUNCTION FN_CANTIDAD_PERSONAS(p_id_reserva NUMBER) RETURN NUMBER IS
    V_TOTAL_PERSONAS NUMBER := 0;
    V_CAP_HABITACION NUMBER;
    CURSOR c_habitaciones IS
        SELECT h.tipo_habitacion
        FROM detalle_reserva DR
        JOIN habitacion h ON dr.id_habitacion = h.id_habitacion
        WHERE dr.id_reserva = p_id_reserva;
BEGIN
    FOR reg IN c_habitaciones LOOP
        --
        IF reg.tipo_habitacion = 'S' THEN v_cap_habitacion := 1;
        ELSIF reg.tipo_habitacion = 'D' THEN v_cap_habitacion := 2;
        ELSIF reg.tipo_habitacion = 'T' THEN v_cap_habitacion := 3;
        ELSIF reg.tipo_habitacion = 'C' THEN v_cap_habitacion := 4;
        ELSE v_cap_habitacion := 2; --asumimos 2 para SE Y SP
        END IF;
        v_total_personas := v_total_personas+ v_cap_habitacion;
    END LOOP;
    
    -- ENC ASO DE QUE LA RESERVA NO TENGA DETALLES, ASUMIMOS COMO MINIMO 1 HUESPED
    IF v_total_personas = 0 THEN RETURN 1; END IF;
    RETURN v_total_personas;
END FN_CANTIDAD_PERSONAS;
/

/*PROCEDIMIENTO ALMACENADO PRINCIPAL*/

CREATE OR REPLACE PROCEDURE SP_PROCESAR_CHECKOUT(p_fecha_proceso DATE, p_valor_dolar NUMBER) IS
--VARIABLES PARA CALCULO EN DOLARES 
    v_alojamiento_dia_usd NUMBER;
    v_alojamiento_usd NUMBER;
    v_consumos_usd NUMBER;
    v_tours_usd NUMBER;
    v_personas  NUMBER;
    v_cobro_personas_usd NUMBER;
    v_subtotal_usd NUMBER;

    v_pct_desc_cons NUMBER;
    v_desc_consumos_usd NUMBER;
    v_desc_agencia_usd NUMBER;
    v_total_usd NUMBER;

    v_agencia   VARCHAR2(100);
    v_err_msg   VARCHAR2(500);
    
    --CURSOR QUE TRAERA LAS RESERVAS QUE TERMINAN EN LA FECHA DE PROCESO
    CURSOR c_checkout IS
        SELECT r.id_reserva, r.id_huesped, h.nom_huesped, h.appat_huesped, h.apmat_huesped, r.estadia
        FROM reserva r
        JOIN huesped h ON r.id_huesped = h.id_huesped
        WHERE r.ingreso + r.estadia = p_fecha_proceso;

BEGIN
    --LIMPIAMOS TABLAS DE RESULTADO Y ERRORES
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_DIARIO_HUESPEDES';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE REG_ERRORES';
    
    -- PROCESAMOS CADA CHECKOUT DEL DIA
    FOR reg IN c_checkout LOOP
        --ALOJAMIENTO: HABITACION + MINIBAR * DIAS DE ESTADIA
        SELECT NVL(SUM(h.valor_habitacion + h.valor_minibar), 0)
        INTO v_alojamiento_dia_USD
        FROM detalle_reserva dr
        JOIN habitacion  h ON dr.id_habitacion = h.id_habitacion
        WHERE dr.id_reserva = reg.id_reserva;
        
        v_alojamiento_USD := v_alojamiento_dia_USD * reg.estadia;
        
        --INTEGRAMOS FUNCIONES Y PACKAGES
        v_consumos_USD := FN_OBTENER_CONSUMOS(reg.id_huesped);
        
        --USAREMOS EL PACJKAGE PARA LOS TOURS Y ASIGNAREMOS A LA VARIABLE PUBLICA
        v_tours_USD := PKG_HOTEL_TOURS.FN_MONTO_TOURS(reg.id_huesped);
        PKG_HOTEL_TOURS.g_monto_tours := v_tours_USD;
        
        v_agencia := FN_OBTENER_AGENCIA(reg.id_huesped);
        
        --COBRO POR PERSONAS EN CADA HABITACION
        v_personas := FN_CANTIDAD_PERSONAS(reg.id_reserva);
        v_cobro_personas_USD := (v_personas * 35000) / p_valor_dolar;
        
        --SUBTOTAL: ALOJAMIENTO + CONSUMOS + TOURS + VALOR PERSONAS
        v_subtotal_usd := v_alojamiento_usd + v_consumos_usd + v_cobro_personas_usd;
        
        /*=====DESCUENTOS=====*/
        --DECUENTO SOBRE CONSUMO SEGUN TRAMOS
        v_pct_desc_cons := FN_PORC_DESCUENTO_CONSUMO(v_consumos_USD);
        v_desc_consumos_USD := v_consumos_USD * v_pct_desc_cons;
        
        --DESCUENTO AGENCIA 'VIAJES ALBERTI' CON UN 12% sobre ALOJAMIENTO + CONS + VALOR PERSONAS X HABITACION
        IF UPPER(TRIM(v_agencia)) = 'VIAJES ALBERTI' THEN
            v_desc_agencia_USD := (v_alojamiento_USD + v_consumos_USD + v_cobro_personas_USD) * 0.12;
        ELSE 
            v_desc_agencia_USD := 0;
        END IF;
        
        --TOTAL USD
        v_total_USD := v_subtotal_USD - v_desc_consumos_USD - v_desc_agencia_USD + PKG_HOTEL_TOURS.g_monto_tours;
        
        --CONVERSION FINAL A CLP Y ALMACENAMIENTO EN REPORTE
        INSERT INTO DETALLE_DIARIO_HUESPEDES(
            ID_HUESPED,NOMBRE,AGENCIA,ALOJAMIENTO,CONSUMOS,TOURS,SUBTOTAL_PAGO,DESCUENTO_CONSUMOS,DESCUENTOS_AGENCIA,TOTAL
        )VALUES (
            reg.id_huesped,
            INITCAP(reg.nom_huesped || ' ' || reg.appat_huesped || ' ' || reg.apmat_huesped), 
            v_agencia,
            ROUND(v_alojamiento_USD * p_valor_dolar),
            ROUND(v_consumos_USD * p_valor_dolar),
            ROUND(PKG_HOTEL_TOURS.g_monto_tours * p_valor_dolar),
            ROUND(v_subtotal_usd * p_valor_dolar),
            ROUND(v_desc_consumos_usd * p_valor_dolar),
            ROUND(v_desc_agencia_usd * p_valor_dolar),
            ROUND(v_total_usd * p_valor_dolar)
            
        );
    END LOOP;
    
    COMMIT;
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('ERROR CRITICO: ' || SQLERRM);
END SP_PROCESAR_CHECKOUT;
/

/*============================================================================

BLOQUES DE EJECUCION Y PRUEBAS

==============================================================================

SET SERVEROUTPUT ON;

BEGIN
    DBMS_OUTPUT.PUT_LINE('Iniciando facturación de Checkouts...');
    
    --AQUI EJECUTAMOS PASANDO LA FEHCA SOLICITADA POR EL DOCUMENTO Y EL DOLAR A 915
    SP_PROCESAR_CHECKOUT(TO_DATE('18/08/2021', 'DD/MM/YYYY'),915);
    
    DBMS_OUTPUT.PUT_LINE('Proceso de facturación finalizado correctamente.');
END;
/

-- Consultas para validar los resultados finales:
SELECT * FROM DETALLE_DIARIO_HUESPEDES ORDER BY total DESC;

-- Consulta para verificar que la Función A capturó los errores de agencias nulas:
SELECT * FROM REG_ERRORES;*/
        

