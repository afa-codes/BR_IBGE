/*
 * ASSERTs - Testes de Regressão da biblioteca genérica (step4).
 * grid_ibgeXX é marcador de schema: o makefile o substitui por grid_ibge10 ou grid_ibge22.
 */

DO $tests$
begin
  RAISE NOTICE '1. Testando conversões de nível hierárquico...';
  ASSERT grid_ibgeXX.level_to_size(0)=500000,     '1.1. Nivel 0 tem 500KM de lado';
  ASSERT grid_ibgeXX.level_to_size(6)=200,        '1.2. Nivel 6 tem 200M de lado';
  ASSERT grid_ibgeXX.prefix_to_level('500KM')=0,  '1.3. 500KM é o nível 0';
  ASSERT grid_ibgeXX.prefix_to_level('200M')=6,   '1.4. 200M é o nível 6';
  ASSERT grid_ibgeXX.level_to_prefix(1)='100KM',  '1.5. Prefixo de L1 é 100KM';
  ASSERT grid_ibgeXX.level_to_prefix(5)='1KM',    '1.6. Prefixo de L5 é 1KM';
  ASSERT grid_ibgeXX.gid_to_level(5300000096300004::bigint)=4, '1.7. Nível hierárquico da célula gid';
  ASSERT grid_ibgeXX.name_to_parts_normalized('5KME5300N9630')=array[4,5300000,9630000], '1.8. name_to_parts_normalized';

  RAISE NOTICE '2. Testando conversões de gid, nome e ponto de célula...';
  ASSERT grid_ibgeXX.name_to_parts('5KME5300N9630')='{5KM,5300,9630}'::text[],        '2.1. Partes de 5KME5300N9630';
  ASSERT grid_ibgeXX.xyLcenter_to_xyLref(5302500,9632500,4)='{5300000,9630000,4,2500}'::int[], '2.2. xyLcenter_to_xyLref';
  ASSERT grid_ibgeXX.name_to_gid('5KME5300N9630')=5300000096300004::bigint,           '2.3. gid de 5KME5300N9630';
  ASSERT grid_ibgeXX.gid_to_xyLref(5300000096300004)='{5300000,9630000,4}'::int[],    '2.4. Coordenadas (do ponto de referência) e nível do gid 5300000096300004';
  ASSERT grid_ibgeXX.gid_to_xyLcenter(5300000096300004)='{5302500,9632500,4}'::int[], '2.5. Coordenadas (do ponto central) e nível do gid 5300000096300004';
  ASSERT grid_ibgeXX.xyLcenter_to_gid(5302500,9632500,4)=5300000096300004::bigint,    '2.6. xyLcenter_to_gid';
  ASSERT grid_ibgeXX.gid_to_name(5300000096300004::bigint)='5KME5300N9630',           '2.7. gid_to_name 5KM';
  ASSERT grid_ibgeXX.gid_to_name(5700000086500001::bigint)='100KME5700N8650',         '2.8. gid_to_name 100KM';
  ASSERT grid_ibgeXX.gid_to_name(4982000078122006::bigint)='200ME49820N78122',        '2.9. gid_to_name 200M';

  RAISE NOTICE '3. Testando busca de célula contendo ponto...';
  --ASSERT grid_ibgeXX.search_cell_bylatlon(-23.550278,-46.633889,1)=5700000086500001::bigint,  '3.1. search_cell_bylatlon ponto ';
  --ASSERT grid_ibgeXX.search_cell('geo:-23.550278,-46.633889',1)=5700000086500001::bigint,     '3.2. search_cell GeoURI';
  --ASSERT grid_ibgeXX.search_cell_bylatlon(-23.550278,-46.633889,6)=5756000087008006::bigint,  '3.3. search_cell_bylatlon ponto ';

  RAISE NOTICE '4. Testando geometria da célula (draw_cell, EPSG:10857)...';
  ASSERT ST_SRID(grid_ibgeXX.draw_cell(5756000087008006))=10857,                      '4.1. draw_cell na projeção da grade (EPSG:10857)';
  ASSERT round(ST_Area(grid_ibgeXX.draw_cell(5300000096300004)))=25000000,            '4.2. célula de 5 km tem 25 km²';
  ASSERT ST_SRID(grid_ibgeXX.draw_cell(5756000087008006,4326))=4326,                  '4.3. draw_cell com p_srid_out=4326';
  ASSERT ST_Equals(grid_ibgeXX.draw_cell_center(5756000087008006), ST_SetSRID(ST_MakePoint(5756100,8700700),10857)), '4.4. centro da célula de 200 m';

  RAISE NOTICE '5. Testando a codificação aritmética do gid (gid = X·10⁹ + Y·10 + L) nos extremos...';
  ASSERT grid_ibgeXX.xyLref_to_gid(5756000,8700800,6)=5756000087008006::bigint,       '5.1. gid do Marco Zero de SP (200 m)';
  ASSERT grid_ibgeXX.gid_to_xyLref(5756000087008006)='{5756000,8700800,6}'::int[],    '5.2. decodificação do gid do Marco Zero';
  ASSERT grid_ibgeXX.gid_to_xyLcenter(5756000087008006)='{5756100,8700700,6}'::int[], '5.3. centro de 200 m: referência no canto superior';
  ASSERT grid_ibgeXX.gid_to_xyLcenter(4314000118740005)='{4314500,11874500,5}'::int[],'5.4. centro de 1 km: referência no canto inferior';
  DECLARE
    r record;
    g bigint;
  BEGIN
    FOR r IN SELECT * FROM (VALUES
        (2800000,  7350000, 0),  -- canto inferior esquerdo da grade
        (7300000, 11850000, 0),  -- último quadrante, Y com 8 dígitos
        (2800000,  7350000, 5), (7799000, 12349000, 5),   -- extremos em 1 km
        (2800000,  7350200, 6), (7799800, 12350000, 6),   -- extremos em 200 m
        (5000000,  9999000, 5), (5000000, 10000000, 5),   -- Y passa de 7 para 8 dígitos
        (5000000,  9999800, 6), (5000000, 10000000, 6), (5000000, 10000200, 6)
      ) t(x,y,lv)
    LOOP
      g := grid_ibgeXX.xyLref_to_gid(r.x, r.y, r.lv);
      ASSERT g = r.x::bigint*1000000000 + r.y::bigint*10 + r.lv,
             format('5.5. codificação de (%s,%s,L%s)', r.x, r.y, r.lv);
      ASSERT grid_ibgeXX.gid_to_xyLref(g) = array[r.x, r.y, r.lv],
             format('5.6. ida e volta de (%s,%s,L%s)', r.x, r.y, r.lv);
      ASSERT grid_ibgeXX.gid_to_level(g) = r.lv AND g % 10 = r.lv AND g & 7 = r.lv,
             format('5.7. nível do gid %s', g);
      ASSERT grid_ibgeXX.name_to_gid(grid_ibgeXX.gid_to_name(g)) = g,
             format('5.8. ida e volta pelo nome IBGE do gid %s', g);
    END LOOP;
  END;
end;
$tests$ LANGUAGE plpgsql;

-- As views de visualização em QGIS (níveis L0 e L1) estão em step4b_censo2010.sql e step4b_censo2022.sql.
