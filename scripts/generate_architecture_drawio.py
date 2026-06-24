#!/usr/bin/env python3
"""Generate architecture.drawio from architecture.draw.io.md specification."""

from __future__ import annotations

import html
import xml.etree.ElementTree as ET
from pathlib import Path
from xml.dom import minidom

REPO_ROOT = Path(__file__).resolve().parent.parent
OUTPUT = REPO_ROOT / "architecture.drawio"

# Styles
STYLE_TITLE = (
    "text;html=1;strokeColor=none;fillColor=none;align=center;verticalAlign=middle;"
    "fontSize=22;fontStyle=1;fontColor=#232F3E;"
)
STYLE_AWS_ACCOUNT = (
    "rounded=1;whiteSpace=wrap;html=1;fillColor=#F2F3F3;strokeColor=#232F3E;"
    "strokeWidth=2;verticalAlign=top;align=left;spacingTop=8;fontStyle=1;fontSize=14;"
)
STYLE_EXTERNAL = (
    "rounded=1;whiteSpace=wrap;html=1;fillColor=#EAECEE;strokeColor=#666666;"
    "strokeWidth=2;verticalAlign=top;align=left;spacingTop=8;fontStyle=1;fontSize=14;"
)
STYLE_LANE = (
    "swimlane;horizontal=0;whiteSpace=wrap;html=1;startSize=28;"
    "fillColor=#FFFFFF;strokeColor=#CCCCCC;fontStyle=1;fontSize=12;"
)
STYLE_SERVICE = (
    "rounded=1;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
    "fontSize=11;fontColor=#232F3E;align=center;verticalAlign=middle;"
)
STYLE_OPTIONAL = (
    "rounded=1;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
    "fontSize=11;fontColor=#232F3E;dashed=1;dashPattern=8 8;align=center;verticalAlign=middle;"
)
STYLE_MAP_BOX = (
    "rounded=1;whiteSpace=wrap;html=1;fillColor=#FFF5F8;strokeColor=#CD2264;"
    "dashed=1;dashPattern=8 8;fontSize=10;align=left;verticalAlign=top;spacingLeft=6;spacingTop=4;"
)
STYLE_S3 = (
    "shape=cylinder3;whiteSpace=wrap;html=1;boundedLbl=1;backgroundOutline=1;"
    "size=12;fillColor=#569A31;strokeColor=#3D7A24;fontColor=#FFFFFF;fontSize=11;"
)
STYLE_NOTE = (
    "shape=note;whiteSpace=wrap;html=1;backgroundOutline=1;size=14;"
    "fillColor=#FFF9E6;strokeColor=#D6B656;fontSize=10;align=left;spacingLeft=6;"
)
STYLE_EDGE = (
    "edgeStyle=orthogonalEdgeStyle;rounded=1;orthogonalLoop=1;jettySize=auto;"
    "html=1;strokeColor=#555555;fontSize=10;"
)
STYLE_EDGE_CONTROL = (
    "edgeStyle=orthogonalEdgeStyle;rounded=1;orthogonalLoop=1;jettySize=auto;"
    "html=1;strokeColor=#0073BB;fontSize=10;"
)
STYLE_EDGE_DATA = (
    "edgeStyle=orthogonalEdgeStyle;rounded=1;orthogonalLoop=1;jettySize=auto;"
    "html=1;strokeColor=#569A31;fontSize=10;"
)
STYLE_EDGE_CONSUMER = (
    "edgeStyle=orthogonalEdgeStyle;rounded=1;orthogonalLoop=1;jettySize=auto;"
    "html=1;strokeColor=#774ADF;fontSize=10;strokeWidth=2;"
)
STYLE_EDGE_DOTTED = (
    "edgeStyle=orthogonalEdgeStyle;rounded=1;orthogonalLoop=1;jettySize=auto;"
    "html=1;strokeColor=#888888;fontSize=9;dashed=1;dashPattern=6 6;"
)

COLORS = {
    "orange": ("#FF9900", "#CC7A00"),
    "pink": ("#FCE8F0", "#CD2264"),
    "lambda": ("#FFF4ED", "#D45B07"),
    "dynamo": ("#EEF1FF", "#527FFF"),
    "glue": ("#F3EEFF", "#774ADF"),
    "athena": ("#F3EEFF", "#774ADF"),
    "cloudwatch": ("#EEF6E8", "#759C3E"),
    "iam": ("#FDEDED", "#DD344C"),
    "external": ("#F5F5F5", "#666666"),
}


def svc_style(color_key: str, optional: bool = False) -> str:
    fill, stroke = COLORS[color_key]
    template = STYLE_OPTIONAL if optional else STYLE_SERVICE
    return template.format(fill=fill, stroke=stroke)


def esc(text: str) -> str:
    return html.escape(text, quote=True)


def add_cell(
    root: ET.Element,
    cell_id: str,
    *,
    value: str = "",
    style: str = "",
    parent: str = "1",
    vertex: bool = False,
    edge: bool = False,
    x: float = 0,
    y: float = 0,
    w: float = 120,
    h: float = 60,
    source: str | None = None,
    target: str | None = None,
) -> None:
    attrs = {"id": cell_id, "parent": parent}
    if value:
        attrs["value"] = value
    if style:
        attrs["style"] = style
    if vertex:
        attrs["vertex"] = "1"
    if edge:
        attrs["edge"] = "1"
    if source:
        attrs["source"] = source
    if target:
        attrs["target"] = target

    cell = ET.SubElement(root, "mxCell", attrs)
    if vertex or edge:
        geo = ET.SubElement(cell, "mxGeometry", {"as": "geometry"})
        if edge:
            geo.set("relative", "1")
        else:
            geo.set("x", str(x))
            geo.set("y", str(y))
            geo.set("width", str(w))
            geo.set("height", str(h))
            geo.set("as", "geometry")


def add_edge(
    root: ET.Element,
    cell_id: str,
    source: str,
    target: str,
    label: str = "",
    style: str = STYLE_EDGE,
) -> None:
    add_cell(
        root,
        cell_id,
        value=label,
        style=style,
        edge=True,
        source=source,
        target=target,
    )


def build_diagram() -> ET.ElementTree:
    model = ET.Element(
        "mxGraphModel",
        {
            "dx": "1422",
            "dy": "900",
            "grid": "1",
            "gridSize": "10",
            "guides": "1",
            "tooltips": "1",
            "connect": "1",
            "arrows": "1",
            "fold": "1",
            "page": "1",
            "pageScale": "1",
            "pageWidth": "1920",
            "pageHeight": "1280",
            "math": "0",
            "shadow": "0",
        },
    )
    root = ET.SubElement(model, "root")
    ET.SubElement(root, "mxCell", {"id": "0"})
    ET.SubElement(root, "mxCell", {"id": "1", "parent": "0"})

    # Title
    add_cell(
        root,
        "title",
        value="DynamoDB → Tableau Reporting Pipeline (Current State)",
        style=STYLE_TITLE,
        vertex=True,
        x=480,
        y=20,
        w=960,
        h=40,
    )

    # AWS Account boundary
    add_cell(
        root,
        "aws-account",
        value="AWS Account",
        style=STYLE_AWS_ACCOUNT,
        vertex=True,
        x=40,
        y=80,
        w=1540,
        h=1080,
    )

    # External zone
    add_cell(
        root,
        "external-zone",
        value="External / Consumer",
        style=STYLE_EXTERNAL,
        vertex=True,
        x=1600,
        y=80,
        w=260,
        h=400,
    )

    # Lanes
    lanes = [
        ("lane1", "Lane 1: Trigger & Orchestration", 120, 1000, 130),
        ("lane2", "Lane 2: Export & Processing", 270, 1000, 280),
        ("lane3", "Lane 3: Catalog & Query", 570, 1000, 200),
        ("lane4", "Lane 4: Observability & Security", 790, 1000, 250),
    ]
    for lane_id, label, y, w, h in lanes:
        add_cell(
            root,
            lane_id,
            value=label,
            style=STYLE_LANE,
            parent="aws-account",
            vertex=True,
            x=20,
            y=y,
            w=w,
            h=h,
        )

    # Lane 1 components
    add_cell(
        root,
        "scheduler",
        value="EventBridge Scheduler&#xa;{env}-daily-reporting&#xa;cron(0 7 * * ? *) UTC",
        style=svc_style("orange"),
        parent="lane1",
        vertex=True,
        x=40,
        y=40,
        w=170,
        h=70,
    )
    add_cell(
        root,
        "sfn",
        value="Step Functions&#xa;{project}-{env}-reporting-pipeline",
        style=svc_style("pink"),
        parent="lane1",
        vertex=True,
        x=240,
        y=30,
        w=200,
        h=90,
    )
    add_cell(
        root,
        "map-box",
        value=(
            "Map Iterator (per table, MaxConcurrency=1)&#xa;"
            "StartExport → Wait → CheckExport → Glue → Crawler (opt) → Succeed"
        ),
        style=STYLE_MAP_BOX,
        parent="lane1",
        vertex=True,
        x=470,
        y=25,
        w=480,
        h=100,
    )

    # Lane 2 components
    add_cell(
        root,
        "dynamodb",
        value="DynamoDB Tables&#xa;(PITR enabled)",
        style=svc_style("dynamo"),
        parent="lane2",
        vertex=True,
        x=40,
        y=50,
        w=150,
        h=80,
    )
    add_cell(
        root,
        "lambda-start",
        value="Lambda&#xa;start_export",
        style=svc_style("lambda"),
        parent="lane2",
        vertex=True,
        x=220,
        y=20,
        w=130,
        h=60,
    )
    add_cell(
        root,
        "lambda-check",
        value="Lambda&#xa;check_export",
        style=svc_style("lambda"),
        parent="lane2",
        vertex=True,
        x=220,
        y=100,
        w=130,
        h=60,
    )
    add_cell(
        root,
        "s3",
        value=(
            "S3 Analytics Bucket&#xa;&#xa;"
            "raw/dynamodb/&#xa;"
            "curated/&#xa;"
            "athena-results/&#xa;"
            "glue-temp/&#xa;"
            "scripts/"
        ),
        style=STYLE_S3,
        parent="lane2",
        vertex=True,
        x=400,
        y=10,
        w=200,
        h=180,
    )
    add_cell(
        root,
        "glue-job",
        value="Glue ETL Job&#xa;dynamodb-to-parquet&#xa;JSON → Parquet",
        style=svc_style("glue"),
        parent="lane2",
        vertex=True,
        x=650,
        y=50,
        w=160,
        h=80,
    )

    # Lane 3 components
    add_cell(
        root,
        "glue-crawler",
        value="Glue Crawler&#xa;(optional)",
        style=svc_style("glue", optional=True),
        parent="lane3",
        vertex=True,
        x=40,
        y=50,
        w=150,
        h=70,
    )
    add_cell(
        root,
        "glue-catalog",
        value="Glue Data Catalog&#xa;{glue_database_name}",
        style=svc_style("glue"),
        parent="lane3",
        vertex=True,
        x=230,
        y=50,
        w=170,
        h=70,
    )
    add_cell(
        root,
        "athena",
        value="Athena Workgroup&#xa;10 GB scan cutoff&#xa;Results → athena-results/",
        style=svc_style("athena"),
        parent="lane3",
        vertex=True,
        x=440,
        y=45,
        w=180,
        h=80,
    )

    # Lane 4 components
    add_cell(
        root,
        "iam-box",
        value=(
            "IAM Roles&#xa;"
            "• scheduler&#xa;"
            "• step-functions&#xa;"
            "• lambda-export&#xa;"
            "• glue&#xa;"
            "• tableau-athena policy"
        ),
        style=svc_style("iam"),
        parent="lane4",
        vertex=True,
        x=40,
        y=30,
        w=200,
        h=130,
    )
    add_cell(
        root,
        "cw-logs",
        value="CloudWatch Logs&#xa;Lambda / Glue / Step Functions",
        style=svc_style("cloudwatch"),
        parent="lane4",
        vertex=True,
        x=280,
        y=40,
        w=200,
        h=70,
    )
    add_cell(
        root,
        "cw-alarms",
        value="CloudWatch Alarms&#xa;(optional)",
        style=svc_style("cloudwatch", optional=True),
        parent="lane4",
        vertex=True,
        x=510,
        y=40,
        w=180,
        h=70,
    )

    # External components
    add_cell(
        root,
        "tableau",
        value="Tableau Desktop/Server&#xa;Athena Connector / JDBC",
        style=svc_style("external"),
        parent="external-zone",
        vertex=True,
        x=40,
        y=50,
        w=180,
        h=80,
    )
    add_cell(
        root,
        "tableau-iam",
        value="Tableau IAM User&#xa;(optional)",
        style=svc_style("iam", optional=True),
        parent="external-zone",
        vertex=True,
        x=40,
        y=160,
        w=180,
        h=60,
    )

    # Callout notes
    notes = [
        (
            "note1",
            "DynamoDB is NOT queried for reporting workloads",
            1100,
            100,
        ),
        (
            "note2",
            "Map state processes reporting tables sequentially (MaxConcurrency=1)",
            1100,
            180,
        ),
        (
            "note3",
            "Glue Crawler is optional (enable_glue_crawler)",
            1100,
            260,
        ),
    ]
    for note_id, text, nx, ny in notes:
        add_cell(
            root,
            note_id,
            value=text,
            style=STYLE_NOTE,
            parent="aws-account",
            vertex=True,
            x=nx,
            y=ny,
            w=400,
            h=60,
        )

    # Control flow edges
    add_edge(root, "e01", "scheduler", "sfn", "StartExecution (daily)", STYLE_EDGE_CONTROL)
    add_edge(root, "e02", "sfn", "lambda-start", "invoke", STYLE_EDGE_CONTROL)
    add_edge(root, "e03", "sfn", "lambda-check", "invoke (poll)", STYLE_EDGE_CONTROL)
    add_edge(root, "e04", "sfn", "glue-job", "startJobRun", STYLE_EDGE_CONTROL)
    add_edge(root, "e05", "sfn", "glue-crawler", "startCrawler (opt)", STYLE_EDGE_CONTROL)

    # Data flow edges
    add_edge(
        root,
        "e06",
        "lambda-start",
        "dynamodb",
        "ExportTableToPointInTime",
        STYLE_EDGE_DATA,
    )
    add_edge(
        root,
        "e07",
        "dynamodb",
        "s3",
        "PITR export write (raw/)",
        STYLE_EDGE_DATA,
    )
    add_edge(root, "e08", "s3", "glue-job", "read raw JSON", STYLE_EDGE_DATA)
    add_edge(root, "e09", "glue-job", "s3", "write Parquet (curated/)", STYLE_EDGE_DATA)
    add_edge(
        root,
        "e10",
        "glue-crawler",
        "glue-catalog",
        "register tables",
        STYLE_EDGE_DATA,
    )
    add_edge(
        root,
        "e11",
        "glue-catalog",
        "athena",
        "table metadata",
        STYLE_EDGE_DATA,
    )
    add_edge(root, "e12", "s3", "athena", "read curated Parquet", STYLE_EDGE_DATA)
    add_edge(root, "e13", "athena", "s3", "query results (athena-results/)", STYLE_EDGE_DATA)

    # Consumer flow
    add_edge(root, "e14", "tableau", "athena", "JDBC / HTTPS :443", STYLE_EDGE_CONSUMER)
    add_edge(root, "e15", "tableau-iam", "athena", "IAM auth", STYLE_EDGE_DOTTED)

    # Observability (dotted)
    add_edge(root, "e16", "lambda-start", "cw-logs", "logs", STYLE_EDGE_DOTTED)
    add_edge(root, "e17", "lambda-check", "cw-logs", "logs", STYLE_EDGE_DOTTED)
    add_edge(root, "e18", "glue-job", "cw-logs", "logs", STYLE_EDGE_DOTTED)
    add_edge(root, "e19", "sfn", "cw-logs", "ERROR logs", STYLE_EDGE_DOTTED)
    add_edge(root, "e20", "cw-logs", "cw-alarms", "metrics (opt)", STYLE_EDGE_DOTTED)

    # Wrap in mxfile
    mxfile = ET.Element(
        "mxfile",
        {
            "host": "app.diagrams.net",
            "agent": "generate_architecture_drawio.py",
            "version": "24.7.17",
            "type": "device",
        },
    )
    diagram = ET.SubElement(
        mxfile,
        "diagram",
        {
            "id": "reporting-pipeline-arch",
            "name": "Architecture",
        },
    )
    diagram.append(model)
    return ET.ElementTree(mxfile)


def prettify(tree: ET.ElementTree) -> str:
    raw = ET.tostring(tree.getroot(), encoding="unicode")
    parsed = minidom.parseString(raw)
    return parsed.toprettyxml(indent="  ")


def main() -> None:
    tree = build_diagram()
    xml_content = prettify(tree)
    # minidom adds XML declaration; draw.io accepts it
    OUTPUT.write_text(xml_content, encoding="utf-8")
    print(f"Wrote {OUTPUT} ({OUTPUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
