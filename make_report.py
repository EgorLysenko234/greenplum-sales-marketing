"""Собрать результаты psql и печатный отчёт. Нужен только Python 3 из образа."""

import argparse
import os
import re
import subprocess
import sys
from decimal import Decimal
from html import escape
from pathlib import Path


PROJECT = Path(__file__).resolve().parent


def run_sql(database, filename, plain=False):
    command = ["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-P", "pager=off", "-d", database]
    if plain:
        command.extend(["-A", "-t", "-F", "|"])
    command.extend(["-f", str(PROJECT / "sql" / filename)])
    result = subprocess.run(
        command, stdout=subprocess.PIPE, encoding="utf-8",
        env={**os.environ, "PGCLIENTENCODING": "UTF8"},
    )
    if result.returncode:
        sys.stderr.write(result.stdout)
        raise SystemExit(result.returncode)
    return result.stdout


def read_sections(log):
    sections = {}
    current = None
    for line in log.splitlines():
        marker = re.fullmatch(r"\[([a-z_]+)\]", line.strip())
        if marker:
            current = marker.group(1)
            sections[current] = []
        elif current and line.strip():
            sections[current].append(line)
    return {name: "\n".join(lines) for name, lines in sections.items()}


def measurements(plans):
    if plans["check"].splitlines() != ["0", "0"]:
        raise ValueError("Результаты сравниваемых запросов различаются. Проверьте планы и загрузку.")
    month_rows, completed, mart_rows = map(int, plans["rows"].split("|"))
    rows = []
    moves = []
    variants = [
        ("dds_actual", "Выручка из DDS"),
        ("cdm_actual", "Выручка из CDM"),
        ("join_by_item", "Позиции по номеру позиции"),
        ("join_by_order", "Позиции по номеру заказа"),
    ]
    for key, label in variants:
        plan = plans[key]
        redistribute = plan.count("Redistribute Motion")
        broadcast = plan.count("Broadcast Motion")
        moves.append(redistribute + broadcast)
        duration = re.search(r"(?:Execution Time|Total runtime):\s*([\d.]+)\s*ms", plan, re.I)
        ms = duration.group(1) if duration else "см. план"
        rows.append(f"<tr><td>{label}</td><td>{redistribute}</td><td>{broadcast}</td><td>{ms}</td></tr>")

    partition_line = next((line.strip() for line in plans["dds_actual"].splitlines()
                           if re.search(r"partitions? (?:selected|scanned|to scan)|subplans removed",
                                        line, re.I)), "")
    if partition_line:
        pruning = f"Строка плана о партициях — <code>{escape(partition_line)}</code>."
    else:
        leaves = sorted(set(re.findall(r"\bfact_orders_[0-9]{6}\b", plans["dds_actual"])))
        pruning = ("В плане DDS указаны партиции <code>" + ", ".join(leaves) + "</code>."
                   if leaves else "Подробности выбора партиций приведены в разделе dds_actual файла plans.txt.")
    if moves[3] < moves[2]:
        join_result = "Совпадающие ключи сократили число узлов пересылки в плане соединения."
    elif moves[3] == moves[2]:
        join_result = "Оба плана соединения содержат одинаковое число узлов пересылки."
    else:
        join_result = "План с распределением позиций по номеру заказа содержит больше узлов пересылки."
    return f"""
<p>В феврале в факте было {month_rows} заказов. В агрегацию из DDS вошли строки
завершённых заказов ({completed}), из CDM — дневные итоги ({mart_rows}). Выручка
совпала для каждой кампании. Оба варианта соединения также дали одинаковую сумму позиций.</p>
<table class="numbers"><thead><tr><th>Запрос</th><th>Redistribute</th><th>Broadcast</th>
<th>Время, мс</th></tr></thead><tbody>{''.join(rows)}</tbody></table>
<p>{join_result} {pruning}</p>
<p class="note">Счётчики показывают узлы Motion указанных типов во всём плане.
Время относится к одному запуску. Четыре бизнес-отчёта сохранены в reports.txt,
полные планы — в plans.txt, результаты локальных сверок — в checks.txt.</p>
"""


def quarter_summary(record):
    buyers, revenue, spend, roi = record.split("|")

    def number(value):
        return format(Decimal(value), ",.2f").replace(",", " ").replace(".", ",")

    roi_text = f"{number(roi)} %" if roi else "не определён"
    return (f"<p><strong>Итоги квартала.</strong> Выручка — {number(revenue)} ₽, "
            f"маркетинговые расходы — {number(spend)} ₽, ROI — {roi_text}. "
            f"Первую покупку совершили {int(buyers)} клиентов.</p>")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("database", help="Имя базы проекта")
    parser.add_argument("output", type=Path, help="Каталог для результатов")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    checks = run_sql(args.database, "06_checks.sql")
    reports = run_sql(args.database, "07_reports.sql")
    plans = run_sql(args.database, "08_plans.sql", plain=True)
    sections = read_sections(plans)
    observed = measurements(sections)
    template = (PROJECT / "report.html").read_text(encoding="utf-8")
    template = template.replace("<!-- quarter -->", quarter_summary(sections["quarter"]))
    before, rest = template.split("<!-- observed -->")
    _, after = rest.split("<!-- /observed -->")
    for name, content in [("checks.txt", checks), ("reports.txt", reports),
                          ("plans.txt", plans), ("report.html", before + observed + after)]:
        (args.output / name).write_text(content, encoding="utf-8")
    print(f"Отчёт и результаты SQL сохранены в {args.output.resolve()}")


if __name__ == "__main__":
    main()
