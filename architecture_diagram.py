#!/usr/bin/env python3
"""
Generate architecture diagram PNG using the diagrams package.

Requires: pip install diagrams graphviz
System:   brew install graphviz  (macOS) or apt install graphviz (Linux)

Usage:
    python architecture_diagram.py
    # Output: architecture_diagram.png
"""

from __future__ import annotations

from pathlib import Path

from diagrams import Cluster, Diagram, Edge
from diagrams.aws.analytics import Athena, Glue, GlueCrawlers, GlueDataCatalog
from diagrams.aws.compute import Lambda
from diagrams.aws.database import Dynamodb
from diagrams.aws.integration import Eventbridge, StepFunctions
from diagrams.aws.management import Cloudwatch
from diagrams.aws.security import IAM
from diagrams.aws.storage import S3
from diagrams.onprem.analytics import Tableau

OUTPUT = Path(__file__).resolve().parent / "architecture_diagram.png"

graph_attr = {
    "fontsize": "14",
    "bgcolor": "white",
    "pad": "0.5",
    "nodesep": "0.8",
    "ranksep": "1.2",
    "splines": "ortho",
}

with Diagram(
    "DynamoDB → Tableau Reporting Pipeline (Current State)",
    filename=str(OUTPUT.with_suffix("")),
    show=False,
    direction="LR",
    graph_attr=graph_attr,
    outformat="png",
):
    with Cluster("External / Consumer"):
        tableau = Tableau("Tableau Desktop/Server\nAthena Connector / JDBC")
        tableau_iam = IAM("Tableau IAM User\n(optional)")

    with Cluster("AWS Account"):
        with Cluster("Lane 1: Trigger & Orchestration"):
            scheduler = Eventbridge("EventBridge Scheduler\n{env}-daily-reporting")
            step_functions = StepFunctions(
                "Step Functions\nMap state (MaxConcurrency=1)"
            )
            scheduler >> Edge(label="StartExecution (daily)") >> step_functions

        with Cluster("Lane 2: Export & Processing"):
            dynamodb = Dynamodb("DynamoDB Tables\n(PITR enabled)")
            start_export = Lambda("start_export")
            check_export = Lambda("check_export")

            with Cluster("S3 Analytics Bucket"):
                s3 = S3(
                    "raw/ | curated/ | athena-results/\nglue-temp/ | scripts/"
                )

            glue_job = Glue("Glue ETL Job\ndynamodb-to-parquet\nJSON → Parquet")

            step_functions >> Edge(label="invoke") >> start_export
            step_functions >> Edge(label="invoke (poll)") >> check_export
            step_functions >> Edge(label="startJobRun") >> glue_job

            start_export >> Edge(label="ExportTableToPointInTime") >> dynamodb
            dynamodb >> Edge(label="PITR export write") >> s3
            s3 >> Edge(label="read raw JSON") >> glue_job
            glue_job >> Edge(label="write Parquet") >> s3

        with Cluster("Lane 3: Catalog & Query"):
            glue_crawler = GlueCrawlers("Glue Crawler\n(optional)")
            glue_catalog = GlueDataCatalog("Glue Data Catalog")
            athena = Athena("Athena Workgroup\n10 GB scan cutoff")

            step_functions >> Edge(label="startCrawler (opt)", style="dashed") >> glue_crawler
            glue_crawler >> Edge(label="register tables", style="dashed") >> glue_catalog
            glue_catalog >> Edge(label="metadata") >> athena
            s3 >> Edge(label="read curated Parquet") >> athena
            athena >> Edge(label="query results") >> s3

        with Cluster("Lane 4: Observability & Security"):
            cw_logs = Cloudwatch("CloudWatch Logs")
            cw_alarms = Cloudwatch("CloudWatch Alarms\n(optional)")
            iam_roles = IAM(
                "IAM Roles\nscheduler | step-functions\nlambda-export | glue"
            )

            start_export >> Edge(style="dotted") >> cw_logs
            check_export >> Edge(style="dotted") >> cw_logs
            glue_job >> Edge(style="dotted") >> cw_logs
            step_functions >> Edge(label="ERROR", style="dotted") >> cw_logs
            cw_logs >> Edge(style="dotted") >> cw_alarms

            _ = iam_roles  # shown for completeness; avoids edge clutter

    tableau >> Edge(label="JDBC / HTTPS :443", color="purple") >> athena
    tableau_iam >> Edge(label="IAM auth", style="dotted") >> athena

print(f"Generated {OUTPUT}")
